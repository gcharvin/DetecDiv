"""Connect to a named, already shared MATLAB session running Detective."""

import argparse
import io
import json
import sys


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--session", help="Name returned by the list command")
    parser.add_argument("--viewer", default="connected", help="MATLAB viewer variable or connected viewer")
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("list")
    commands.add_parser("status")
    commands.add_parser("catalog")
    assist = commands.add_parser("assist")
    assist.add_argument("action")
    assist.add_argument("argument", nargs="?")
    select = commands.add_parser("select")
    select.add_argument("project", type=int)
    select.add_argument("fov", type=int)
    select.add_argument("roi", type=int)
    args = parser.parse_args()

    try:
        import matlab.engine
    except ImportError:
        parser.error("Install the MATLAB Engine for Python for your MATLAB version.")

    names = matlab.engine.find_matlab()
    if args.command == "list":
        print(json.dumps(names))
        return
    if not args.session and len(names) == 1:
        args.session = names[0]
    if not args.session:
        parser.error("Choose a shared MATLAB session with --session. Use list to see available sessions.")
    if args.session not in names:
        parser.error("The named shared MATLAB session is unavailable.")

    engine = matlab.engine.connect_matlab(args.session)
    try:
        values = []
        if args.command == "select":
            values = [float(args.project), float(args.fov), float(args.roi)]
        elif args.command == "assist":
            values = [args.action]
            if args.argument is not None:
                values.append(args.argument)
        output = io.StringIO()
        result = engine.detecdiv_agent_bridge_json(
            args.viewer, args.command, *values, stdout=output, stderr=output
        )
        if output.getvalue():
            print(output.getvalue(), file=sys.stderr, end="")
        print(json.dumps(json.loads(result), ensure_ascii=False, indent=2))
    finally:
        engine.quit()


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(str(error), file=sys.stderr)
        sys.exit(1)
