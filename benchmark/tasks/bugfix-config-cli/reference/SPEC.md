# configkit specification

`configkit` builds one configuration mapping from several layers. This document
is the single source of truth for its behaviour. Anything not stated here is an
implementation detail and must not be relied on.

The package targets Python 3.8+ and uses the standard library only.

## 1. Data model

A configuration is a mapping (dictionary) whose values are JSON-like: mappings,
lists, strings, numbers, booleans, or `None`.

Layers are merged into that mapping from lowest to highest precedence. When two
layers define the same key:

- if both values are mappings, they are merged recursively (deep merge);
- in every other case (including lists) the higher-precedence value replaces
  the lower-precedence value completely.

Inputs passed to the public API are never modified.

## 2. Public library API

```python
from configkit import load_config, ConfigError
```

```python
load_config(defaults=None, *, config_files=(), user_path=UNSET,
            project_path=UNSET, environ=None, overrides=(), cwd=None) -> dict
```

`UNSET` is a private sentinel; callers reproduce it by omitting the argument.

- `defaults` is the lowest-precedence mapping. `None` means `{}`. A non-mapping
  raises `ConfigError`.
- `config_files` is a sequence of paths. They are applied in the order given
  (the first entry is lower precedence than the second).
- `user_path`:
  - omitted: the user configuration location is discovered (section 3);
  - `None`: the user layer is disabled;
  - a path: that file is the user layer.
- `project_path`:
  - omitted: `<cwd>/configkit.json`;
  - `None`: the project layer is disabled;
  - a path: that file is the project layer.
- `environ` is a mapping used for the environment layer, for `${VAR}`
  expansion, and for `CONFIGKIT_USER_CONFIG`. `None` means `os.environ`.
- `overrides` is a sequence of `"KEY=VALUE"` strings applied in order.
- `cwd` is the directory used for project discovery. `None` means
  `os.getcwd()`. It has no effect on path resolution (section 8).

`ConfigError` is raised for every configuration error described below. It is
exported from the package root.

### Source precedence

From lowest to highest:

1. `defaults`
2. user configuration file
3. project configuration file
4. `config_files`, in the given order
5. environment variables
6. `overrides`, in the given order

A later source wins according to the merge rule in section 1.

## 3. Configuration files

A configuration file is UTF-8 encoded JSON whose top-level value is an object.
The object's values keep their JSON types; scalar coercion (section 6) is not
applied to file values.

Discovery and errors:

- If a configuration file path does not exist, that layer is silently skipped.
  This includes entries of `config_files`.
- If a file exists but cannot be read (for example it is a directory or
  permission is denied), `ConfigError` is raised.
- If a file contains invalid JSON or its top-level value is not an object,
  `ConfigError` is raised.

The user configuration path, when `user_path` is omitted, is chosen in this
order:

1. the value of `CONFIGKIT_USER_CONFIG` in `environ`, if set and non-empty;
2. `<XDG_CONFIG_HOME>/configkit/config.json`, if `XDG_CONFIG_HOME` is set and
   non-empty;
3. `~/.config/configkit/config.json` (the `~` is expanded by
   `os.path.expanduser`).

`CONFIGKIT_USER_CONFIG` is reserved: it never contributes to the environment
layer (section 4).

## 4. Environment layer

Every variable in `environ` whose name starts with `CONFIGKIT_` contributes one
key, except the reserved `CONFIGKIT_USER_CONFIG`. The rest of the name is
lowercased and split on the double underscore `__`; the resulting segments form
a nested key path. A single underscore inside a segment is kept.

Example: `CONFIGKIT_DB__HOST=db.local` produces `{"db": {"host": "db.local"}}`.

Names whose remainder is empty, contains characters outside
`[A-Za-z0-9_]`, or splits into an empty segment are ignored. Environment values
are strings and are coerced with the rules in section 6. They are not subject to
`${VAR}` expansion.

## 5. Override syntax

Each override string is `KEY=VALUE`; it is split at the first `=`. The key must
be non-empty. The value is everything after that `=` (it may be empty) and is
coerced with the rules in section 6. A string without `=` or with an empty key
raises `ConfigError`.

A key is a dot-separated path. Empty components are invalid. Each component is:

```
name            a mapping key
name[<digits>]  one list element
name[]          append one list element
```

- `name` matches `[A-Za-z_][A-Za-z0-9_-]*`.
- `<digits>` is `0`, or a non-zero digit followed by digits (`01` is invalid).
- `[]` may only be the last component.

Navigation and assignment:

- A plain `name` creates an intermediate mapping when the key is missing, and
  assigns the value when it is the last component. An intermediate value that
  exists and is not a mapping raises `ConfigError`.
- `name[<n>]` requires the value at `name` to be a list; if `name` is missing a
  new list is created. Indices are zero-based. `n` less than the current length
  replaces that element; `n` equal to the current length appends; `n` greater
  than the current length raises `ConfigError`. When the component is not the
  last one, the selected element must be a mapping (an appended `{}` is created
  when `n` equals the length), otherwise `ConfigError` is raised.
- `name[]` requires the value at `name` to be a list; if `name` is missing a new
  list is created. It appends the value. An existing non-list value raises
  `ConfigError`. The `[]` marker is not part of the stored key.

Examples:

- `db.port=5432`
- `features[1]=on`
- `tags[]=extra`

## 6. Scalar coercion

Coercion is applied to environment values and override values, never to values
that already came from JSON files. The input is always a string and is matched
exactly (no trimming and no quote processing):

1. the exact text `null` (lowercase) becomes `None`;
2. case-insensitive `true`, `yes`, `on` become `True`;
3. case-insensitive `false`, `no`, `off` become `False`;
4. `-?(0|[1-9][0-9]*)` becomes an `int`;
5. `-?(0|[1-9][0-9]*)\.[0-9]+` becomes a `float`;
6. everything else stays the original string.

Consequences: `0` and `1` are integers, not booleans; `Null` and `NULL` are
strings; the empty string is the empty string.

## 7. `${VAR}` expansion

Expansion applies to every string value inside configuration files, recursively
through mappings and lists. Keys are never expanded. It does not apply to
defaults, environment-layer values, or override values.

Within a string:

- `${NAME}`, where `NAME` matches `[A-Za-z_][A-Za-z0-9_]*`, is replaced by the
  value of `NAME` in `environ`. If `NAME` is missing, `ConfigError` is raised.
- `$$` becomes one literal `$`. This is handled in the same single pass as
  variable expansion, so `$${NAME}` becomes the literal text `${NAME}` and is
  not expanded.
- Expansion is single-pass and non-recursive: a `$` or `${NAME}` that appears
  in a substituted value is not processed again.
- Any other `$` sequence is left unchanged.

## 8. Path-valued keys

Some configuration values are filesystem paths. A key is path-valued when its
name is exactly `path`, `file`, or `dir`, or when it ends with `_path`, `_file`,
or `_dir` (case-sensitive).

For every path-valued key whose value is a string:

- if the value is empty or absolute (`os.path.isabs`), it is left unchanged;
- if it starts with `~`, it is left unchanged (`~` is not expanded);
- otherwise it is resolved against the directory containing the configuration
  file that defined it:

  ```
  os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(file)), value))
  ```

Resolution happens per file, before that file is merged into the configuration,
so a value keeps the directory of the file it came from. It applies recursively
through mappings, including mappings nested inside lists. Values from
`defaults`, the environment layer, and overrides are not resolved.

## 9. Command line interface

```
python3 -m configkit [--config PATH]... [--set KEY=VALUE]...
                     [--get KEY] [--no-user] [--no-project]
```

- `--config PATH` may be repeated; the paths are the `config_files` layer in
  command-line order.
- `--set KEY=VALUE` may be repeated; the strings are the `overrides` layer in
  command-line order.
- `--no-user` disables the user layer; `--no-project` disables the project
  layer. Without them the normal discovery rules apply (project file relative
  to the current working directory).
- With `--get KEY`, the value at `KEY` (same key syntax as overrides, without
  the `[]` marker) is printed as JSON using `json.dumps(value, sort_keys=True)`
  followed by a newline, and the exit status is 0. If the key is missing, a
  message is printed to stderr and the exit status is 1.
- Without `--get`, the whole configuration is printed as JSON with
  `indent=2, sort_keys=True` followed by a newline, and the exit status is 0.
- A `ConfigError` (including an invalid override) prints
  `configkit: error: <message>` to stderr and exits with status 1. Command-line
  usage errors are handled by `argparse` and exit with status 2.

## 10. Worked example

```python
from configkit import load_config

config = load_config(
    defaults={"db": {"host": "localhost", "port": 5432}},
    project_path="configkit.json",
    environ={"CONFIGKIT_DB__HOST": "db.internal"},
    overrides=["db.port=6000"],
)
```

With `configkit.json` containing `{"db": {"port": 7000}, "tags": []}`, the
result is:

```python
{"db": {"host": "db.internal", "port": 6000}, "tags": []}
```
