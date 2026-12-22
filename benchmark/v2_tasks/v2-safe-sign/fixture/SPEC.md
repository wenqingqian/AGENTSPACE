# Function specification

`clean_code(s)` strips surrounding whitespace, then removes ALL leading `+` characters and trailing `%` characters (e.g. `'  ++42% '` -> `'42'`, `'plain'` -> `'plain'`).

Standard library Python only; keep module path `app_logic.py`.
