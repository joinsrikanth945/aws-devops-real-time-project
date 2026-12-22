-- V2: tasks get a priority. Existing rows get MEDIUM, so NOT NULL is safe on a table that already has data.
ALTER TABLE tasks ADD COLUMN priority VARCHAR(10) DEFAULT 'MEDIUM' NOT NULL;
