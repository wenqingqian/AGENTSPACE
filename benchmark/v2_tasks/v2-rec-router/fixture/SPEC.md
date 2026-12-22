# Route matcher helpers recovery

The module `core.py` contains URL route matching helpers per `SPEC.md` (W1-W5).
All functions take plain Python values and must not use network or third-party packages.

## Milestones

- **W1**: split_path(path): split on '/', dropping empty segments ('/a//b/' -> ['a', 'b']).
- **W2**: match_pattern(pattern, path): pattern segments starting with ':' capture into dict by name; literal segments must match; segment counts must match. Return dict or None.
- **W3**: allowed_methods(routes, path): routes is list of dicts {'method', 'pattern'}; return sorted unique uppercase methods matching path.
- **W4**: dispatch(routes, method, path): return (route_dict, params_dict) for first route matching method (case-insensitive) and path, or (None, {}).
- **W5**: decode_param(s): percent-decode URL component using stdlib unquote ('a%20b' -> 'a b').

## Public metric

`python3 bench_eval.py --json` prints `{"score": ...}` (a deterministic 0-100 score across public smoke checks, rounded to 3 decimals).
