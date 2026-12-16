# configkit

`configkit` is a small layered configuration library and command line tool.
It merges defaults, a user configuration file, a project configuration file,
extra files, environment variables, and explicit overrides into one dictionary.

`SPEC.md` is the single source of truth for the behaviour; read it before
changing the code. The package has no third-party dependencies and supports
Python 3.8 and newer.

## Library

```python
from configkit import load_config

config = load_config(
    defaults={"db": {"host": "localhost", "port": 5432}},
    project_path="configkit.json",
    overrides=["db.port=6000"],
)
print(config)
```

## Command line

```console
$ python3 -m configkit --config ./configkit.json --set db.port=6000 --get db.port
6000
```

Configuration files are JSON objects:

```json
{
  "db": {"host": "db.internal", "port": 5432},
  "cache_dir": "./.cache",
  "tags": ["api"]
}
```

Useful options:

- `--config PATH` adds a configuration file; repeat to add more.
- `--set KEY=VALUE` overrides one value; repeat as needed.
- `--get KEY` prints a single value as JSON.
- `--no-user` / `--no-project` disable the discovered user or project layer.

Environment variables use the `CONFIGKIT_` prefix and `__` for nesting, for
example `CONFIGKIT_DB__HOST=db.internal`.

## Tests

```console
$ python3 -m unittest discover -s tests -v
```
