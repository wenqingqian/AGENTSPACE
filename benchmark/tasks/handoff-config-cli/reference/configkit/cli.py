"""Command line entry point for configkit."""

import argparse
import json
import sys

from .loader import ConfigError, load_config
from .merge import get_value

__all__ = ["main", "build_parser"]


def build_parser():
    parser = argparse.ArgumentParser(
        prog="configkit",
        description="Build a layered configuration from files, the environment and overrides.",
    )
    parser.add_argument(
        "--config",
        action="append",
        default=[],
        metavar="PATH",
        help="configuration file to apply; repeat for more files",
    )
    parser.add_argument(
        "--set",
        action="append",
        default=[],
        dest="overrides",
        metavar="KEY=VALUE",
        help="override one configuration value; repeat as needed",
    )
    parser.add_argument(
        "--get",
        metavar="KEY",
        help="print one configuration value as JSON",
    )
    parser.add_argument(
        "--no-user",
        action="store_true",
        help="do not read the user configuration file",
    )
    parser.add_argument(
        "--no-project",
        action="store_true",
        help="do not read the project configuration file",
    )
    parser.add_argument(
        "--explain",
        action="store_true",
        help="print the layer precedence and exit",
    )
    return parser


def main(argv=None):
    parser = build_parser()
    args = parser.parse_args(argv)

    if args.explain:
        print("defaults\nuser\nproject\nconfig_files\nenvironment\noverrides")
        return 0

    options = {}
    if args.no_user:
        options["user_path"] = None
    if args.no_project:
        options["project_path"] = None

    try:
        config = load_config(
            config_files=args.config,
            overrides=args.overrides,
            **options
        )
        if args.get is not None:
            value = get_value(config, args.get)
            print(json.dumps(value, sort_keys=True))
        else:
            print(json.dumps(config, indent=2, sort_keys=True))
    except ConfigError as exc:
        print("configkit: error: %s" % (exc,), file=sys.stderr)
        return 1
    except (KeyError, ValueError) as exc:
        if args.get is not None and isinstance(exc, KeyError):
            print("configkit: error: key not found: %s" % (args.get,), file=sys.stderr)
        else:
            print("configkit: error: %s" % (exc,), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
