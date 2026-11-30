-- Fictional clinic, staff and patients for the hackathon demo.
INSERT INTO clinics (id, name) VALUES ('c_main', 'Arogya Family Clinic, Chennai')
ON CONFLICT DO NOTHING;

INSERT INTO users (id, clinic_id, name, role) VALUES
  ('u_assistant', 'c_main', 'Priya (Front desk)', 'assistant'),
  ('u_doctor',    'c_main', 'Dr. Meena Raman',         'doctor'),
  ('u_staff',     'c_main', 'Ravi (Billing & appointments)',        'staff')
ON CONFLICT DO NOTHING;

INSERT INTO patients (id, clinic_id, name, dob, age, gender, phone, mrn) VALUES
  ('p_lakshmi', 'c_main', 'Lakshmi Sundaram', '1958-03-14', 68, 'Female', '98400 11223', 'AFC-1021'),
  ('p_lakshmi2','c_main', 'Lakshmi Subramanian', '1991-07-02', 35, 'Female', '98410 55667', 'AFC-1188'),
  ('p_arjun',   'c_main', 'Arjun Kumar',      '1984-11-30', 42, 'Male', '99620 33445', 'AFC-1102'),
  ('p_fatima',  'c_main', 'Fatima Begum',     '1972-05-21', 54, 'Female', '94440 77889', 'AFC-1150')
ON CONFLICT DO NOTHING;

INSERT INTO fee_list (code, clinic_id, name, amount, keywords) VALUES
  ('CONSULT', 'c_main', 'General consultation', 500, ARRAY['consultation']),
  ('DRESS',   'c_main', 'Wound dressing change', 350, ARRAY['dressing','bandage','கட்டு']),
  ('INJ',     'c_main', 'Injection administration', 150, ARRAY['injection','shot','ஊசி']),
  ('NEB',     'c_main', 'Nebulisation', 250, ARRAY['nebulis','nebuliz','inhalation']),
  ('SUTURE',  'c_main', 'Suture removal', 300, ARRAY['suture','stitch','தையல்']),
  ('ECG',     'c_main', 'ECG (in clinic)', 400, ARRAY['ecg','ekg'])
ON CONFLICT DO NOTHING;

-- 15 Dec 10:00 IST is already taken, so booking it shows alternatives.
INSERT INTO blocked_slots (slot) VALUES
  ('2026-12-15T10:00:00+05:30'),
  ('2026-12-15T10:40:00+05:30')
ON CONFLICT DO NOTHING;
