# Fix the in-process web framework

`webframe` is a small Python framework that routes HTTP-like requests without
opening sockets: `App.handle(method, path, headers, body)` runs the middleware
chain, finds a route, calls the handler, and returns a `Response`. `SPEC.md` is
the single source of truth for the intended behaviour; `README.md` shows
typical usage.

The implementation does not follow its specification. Your job is to find and
fix every behaviour that contradicts `SPEC.md`, across routing, request
parsing, middleware, error handling, and the application entry point.

Start by reading `SPEC.md` end to end, then:

```console
$ python3 -m unittest discover -s tests -v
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
- Keep the documented public API and module layout intact.
- Fix root causes in the package modules. Do not special-case particular
  routes, headers, or test inputs.
- The package must work on macOS and Linux.

## Definition of done

- Every rule stated in `SPEC.md` holds, including routing and method handling,
  query parsing, route parameter decoding, middleware order, JSON body
  parsing, exception handlers, header lookup, and the `HEAD` rule.
- `python3 -m unittest discover -s tests -v` passes, including the tests you
  add.
- No files outside the project tree are needed at runtime.

Time budget: 90 minutes.
