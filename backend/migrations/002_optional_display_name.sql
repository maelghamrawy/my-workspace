-- Allow empty display_name at register; Name Setup fills it via PATCH /me.
ALTER TABLE users DROP CONSTRAINT IF EXISTS users_display_name_check;
ALTER TABLE users
  ADD CONSTRAINT users_display_name_check
  CHECK (char_length(trim(display_name)) <= 80);
