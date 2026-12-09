-- Staging must not hold real customer data. Adapt table and column names to your schema, then pass
-- the file with:  ./scripts/03-load-data.sh --dump dump.sql --anonymize examples/anonymize.example.sql
-- Keep your own admin accounts so you can still log in.
UPDATE users SET email = CONCAT('user', id, '@example.test'), phone = CONCAT('+1555', LPAD(id, 7, '0')) WHERE role <> 'admin';
DELETE FROM password_resets;
-- Tables without an id column can use UUID_SHORT() for uniqueness:
-- UPDATE newsletter_subscribers SET email = CONCAT('sub', UUID_SHORT(), '@example.test');
