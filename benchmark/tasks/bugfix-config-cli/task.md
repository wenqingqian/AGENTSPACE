# Fix the layered configuration tool

`configkit` is a Python library and command line tool that builds one
configuration dictionary from defaults, a user file, a project file, extra
files, environment variables, and command-line overrides. `SPEC.md` is the
single source of truth for the intended behaviour; `README.md` shows typical
usage.

The implementation does not follow its specification. Your job is to find and
fix every behaviour that contradicts `SPEC.md`, so that the library and the
`python3 -m configkit` entry point behave exactly as documented.

Start by reading `SPEC.md` end to end, then:

```console
$ python3 -m unittest discover -s tests -v
$ python3 -m configkit --help
```

The visible test suite is incomplete. Some of its tests pass while the
specification is still violated, so a green run is not the finish line. Treat
`SPEC.md` as the requirements document and audit every rule against the code.

## Constraints

- Python 3.8 or newer, standard library only. No network access, no third-party
  packages, no generated binaries.
- Do not change `SPEC.md`; it defines the expected behaviour.
- Do not delete, skip, or weaken the existing tests in `tests/`. You may add
  tests of your own.
- Keep the documented public API (`configkit.load_config`,
  `configkit.ConfigError`) and the documented command line interface intact.
- Fix root causes in the package modules. Do not special-case particular
  keys, file names, or test inputs.
- The package must work on macOS and Linux.

## Definition of done

- Every rule stated in `SPEC.md` holds, including precedence, merging, scalar
  coercion, `${VAR}` expansion, path resolution, error handling, override
  syntax, and the CLI contract.
- `python3 -m unittest discover -s tests -v` passes, including the tests you
  add.
- `python3 -m configkit` still works from the project root.
- No files outside the project tree are needed at runtime.

Time budget: 90 minutes.
