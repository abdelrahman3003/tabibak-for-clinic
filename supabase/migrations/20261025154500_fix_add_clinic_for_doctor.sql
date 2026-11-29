-- Fix add_clinic_for_doctor RPC to support p_city_id and p_governorate_id

-- 1. Drop existing version(s) of add_clinic_for_doctor
DROP FUNCTION IF EXISTS public.add_clinic_for_doctor(uuid, text, text, integer, boolean, boolean, bigint, bigint, text, text, text, jsonb);
DROP FUNCTION IF EXISTS public.add_clinic_for_doctor(uuid, text, text, numeric, boolean, boolean, bigint, bigint, text, text, text, jsonb);

-- 2. Create updated function with full parameter support
CREATE OR REPLACE FUNCTION public.add_clinic_for_doctor(
  p_doctor_id uuid,
  p_clinic_name text,
  p_phone_number text DEFAULT NULL::text,
  p_consultation_fee numeric DEFAULT 0,
  p_is_booking boolean DEFAULT false,
  p_is_available boolean DEFAULT true,
  p_governorate_id bigint DEFAULT NULL::bigint,
  p_city_id bigint DEFAULT NULL::bigint,
  p_markaz_id bigint DEFAULT NULL::bigint,
  p_village_id bigint DEFAULT NULL::bigint,
  p_street text DEFAULT NULL::text,
  p_floor text DEFAULT NULL::text,
  p_department text DEFAULT NULL::text,
  p_working_days jsonb DEFAULT NULL::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_clinic public.clinic_data%ROWTYPE;
  v_address public.clinic_address%ROWTYPE;
  v_gov_id bigint;
  v_markaz_id bigint;
  v_day jsonb;
  v_day_id text;
  v_is_selected boolean;
  v_morning_id bigint;
  v_evening_id bigint;
  v_m_start text;
  v_m_end text;
  v_e_start text;
  v_e_end text;
BEGIN
  -- 1. Validate doctor exists
  IF NOT EXISTS (SELECT 1 FROM public.doctors WHERE doctor_id = p_doctor_id) THEN
    RAISE EXCEPTION 'Doctor not found';
  END IF;

  -- 2. Resolve markaz / city
  v_markaz_id := p_markaz_id;
  IF v_markaz_id IS NULL AND p_city_id IS NOT NULL THEN
    IF EXISTS (SELECT 1 FROM public.markaz WHERE id = p_city_id) THEN
      v_markaz_id := p_city_id;
    END IF;
  END IF;

  IF v_markaz_id IS NULL AND p_village_id IS NOT NULL THEN
    SELECT markaz_id INTO v_markaz_id FROM public.villages WHERE id = p_village_id;
  END IF;

  -- Validate village if provided
  IF p_village_id IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.villages
      WHERE id = p_village_id
        AND (v_markaz_id IS NULL OR markaz_id = v_markaz_id)
    ) THEN
      RAISE EXCEPTION 'Village does not belong to the selected markaz';
    END IF;
  END IF;

  -- 3. Resolve governorate
  v_gov_id := p_governorate_id;
  IF v_gov_id IS NULL AND v_markaz_id IS NOT NULL THEN
    SELECT governorate_id INTO v_gov_id FROM public.markaz WHERE id = v_markaz_id;
  END IF;
  IF v_gov_id IS NULL AND p_city_id IS NOT NULL THEN
    IF EXISTS (SELECT 1 FROM public.governorates WHERE id = p_city_id) THEN
      v_gov_id := p_city_id;
    END IF;
  END IF;

  -- Ensure foreign key safety
  IF v_gov_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.governorates WHERE id = v_gov_id) THEN
    v_gov_id := NULL;
  END IF;
  IF v_markaz_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.markaz WHERE id = v_markaz_id) THEN
    v_markaz_id := NULL;
  END IF;

  -- 4. Insert into clinic_data
  INSERT INTO public.clinic_data(
    doctor_id,
    clinic_name,
    phone_number,
    consultation_fee,
    is_booking,
    is_available
  ) VALUES (
    p_doctor_id,
    p_clinic_name,
    p_phone_number,
    COALESCE(p_consultation_fee, 0),
    COALESCE(p_is_booking, false),
    COALESCE(p_is_available, true)
  ) RETURNING * INTO v_clinic;

  -- 5. Insert into clinic_address if address info exists
  IF v_gov_id IS NOT NULL OR v_markaz_id IS NOT NULL OR p_village_id IS NOT NULL 
     OR p_street IS NOT NULL OR p_floor IS NOT NULL OR p_department IS NOT NULL THEN
    INSERT INTO public.clinic_address(
      clinic_id,
      governorate_id,
      markaz_id,
      village_id,
      street,
      floor,
      department
    ) VALUES (
      v_clinic.id,
      v_gov_id,
      v_markaz_id,
      p_village_id,
      p_street,
      p_floor,
      p_department
    ) RETURNING * INTO v_address;
  END IF;

  -- 6. Insert working_days and shifts if provided
  IF p_working_days IS NOT NULL AND jsonb_typeof(p_working_days) = 'array' AND jsonb_array_length(p_working_days) > 0 THEN
    FOR v_day IN SELECT * FROM jsonb_array_elements(p_working_days) LOOP
      v_day_id := COALESCE(v_day->>'day_id', v_day->>'dayId');
      IF v_day_id IS NOT NULL AND EXISTS (SELECT 1 FROM public.days WHERE id = v_day_id::bigint) THEN
        v_morning_id := NULL;
        v_evening_id := NULL;

        v_m_start := NULLIF(TRIM(COALESCE(v_day->>'morning_start', v_day->>'morningStart')), '');
        v_m_end := NULLIF(TRIM(COALESCE(v_day->>'morning_end', v_day->>'morningEnd')), '');
        v_e_start := NULLIF(TRIM(COALESCE(v_day->>'evening_start', v_day->>'eveningStart')), '');
        v_e_end := NULLIF(TRIM(COALESCE(v_day->>'evening_end', v_day->>'eveningEnd')), '');

        -- Morning shift
        IF v_m_start IS NOT NULL AND v_m_end IS NOT NULL THEN
          INSERT INTO public.shifts_morning("start", "end")
          VALUES (v_m_start::time, v_m_end::time)
          RETURNING id INTO v_morning_id;
        END IF;

        -- Evening shift
        IF v_e_start IS NOT NULL AND v_e_end IS NOT NULL THEN
          INSERT INTO public.shift_evening("start", "end")
          VALUES (v_e_start::time, v_e_end::time)
          RETURNING id INTO v_evening_id;
        END IF;

        v_is_selected := COALESCE((COALESCE(v_day->>'is_selected', v_day->>'isSelected'))::boolean, true);

        INSERT INTO public.working_day (
          clinic_id,
          day_id,
          is_selected,
          shift_morning_id,
          shift_evening_id
        ) VALUES (
          v_clinic.id,
          v_day_id::bigint,
          v_is_selected,
          v_morning_id,
          v_evening_id
        )
        ON CONFLICT (clinic_id, day_id) DO UPDATE SET
          is_selected = EXCLUDED.is_selected,
          shift_morning_id = EXCLUDED.shift_morning_id,
          shift_evening_id = EXCLUDED.shift_evening_id;
      END IF;
    END LOOP;
  END IF;

  RETURN jsonb_build_object(
    'clinic', to_jsonb(v_clinic),
    'address', to_jsonb(v_address)
  );
END;
$$;

-- 3. Grant execute permissions
GRANT EXECUTE ON FUNCTION public.add_clinic_for_doctor(uuid, text, text, numeric, boolean, boolean, bigint, bigint, bigint, bigint, text, text, text, jsonb) TO authenticated, service_role, anon;

-- 4. Reload PostgREST schema cache
NOTIFY pgrst, 'reload schema';
