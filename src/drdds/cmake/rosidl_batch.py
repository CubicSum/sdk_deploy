#!/usr/bin/env python3
# Copyright 2026 DeepRobotics
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

"""Run the rosidl generators of one interface package in one process tree.

The stock build starts a Python interpreter for every generator, and each of
them imports its modules and parses every IDL file again. This script takes the
generator commands exactly as the generators' CMake code registered them (see
rosidl_batch.cmake) and

1. parses the IDL files of the package once with the stock parser,
2. runs the type description generator, whose output the C and C++ generators
   read, in a forked worker,
3. runs every remaining generator in a forked worker, at most --jobs at a time.

A worker runs the unmodified generator script as "__main__" of this interpreter
with the arguments it was given; through the fork it shares the parsed IDL
files and the imported modules. When a generator does not succeed in-process,
the worker runs it again in a fresh interpreter, exactly as the stock build
would. No generator is skipped and nothing is generated differently.

The batch runs in two stages (--only and --skip name the generators of each):
first the type description generator and the C++ generator, which write the
headers every consumer of the interfaces compiles against, then the others.
The first stage runs while CMake configures the package (ROSIDL_BATCH_AT_CONFIGURE),
so that the build starts with the headers there; the second runs by the build
rule at the same time as the code that only needs the headers compiles. Each
stage runs again by its build rule when an interface file changed without CMake
being run again. With --inputs the script exits at once when every output is
newer than every input.

--self-test exits with 0 when the generators can be run this way on this system.
"""

import argparse
import json
import os
import runpy
import sys
import time
import traceback

TYPE_DESCRIPTION = "rosidl_generator_type_description"

# The generators to start first when there are fewer workers than generators,
# the slowest first; they are named by their script names.
START_ORDER = [
    "rosidl_generator_py",
    "rosidl_generator_c",
    "rosidl_typesupport_fastrtps_c",
    "rosidl_typesupport_fastrtps_cpp",
    "rosidl_generator_cpp",
    "rosidl_typesupport_introspection_c",
    "rosidl_typesupport_introspection_cpp",
    "rosidl_typesupport_c",
    "rosidl_typesupport_cpp",
    "rosidl_generator_rs",
]


def generator_name(command):
    return os.path.basename(command["script"])


def generator_arguments_file(argv):
    """The value of --generator-arguments-file of a generator command."""
    for i, arg in enumerate(argv[:-1]):
        if arg == "--generator-arguments-file":
            return argv[i + 1]
    return None


def idl_files(commands):
    """The absolute paths of the IDL files of the package, from all argument files."""
    paths = []
    for command in commands:
        arguments_file = generator_arguments_file(command["args"])
        if not arguments_file or not os.path.exists(arguments_file):
            continue
        try:
            with open(arguments_file, "r", encoding="utf-8") as f:
                tuples = json.load(f).get("idl_tuples", [])
        except (OSError, ValueError):
            continue
        for tuple_ in tuples:
            base, _, relative = tuple_.rpartition(":")
            path = os.path.normpath(os.path.join(base, relative))
            if os.path.exists(path) and path not in paths:
                paths.append(path)
    return paths


def parse_once(paths):
    """Parse the IDL files now and let the generators reuse the results.

    Returns the number of files parsed, or 0 when the stock parser is not
    importable here; the generators then parse the files themselves.
    """
    try:
        from rosidl_parser.definition import IdlLocator
        from rosidl_parser import parser as rosidl_parser
    except ImportError:
        return 0

    original = rosidl_parser.parse_idl_file
    cache = {}
    for path in paths:
        try:
            cache[path] = original(IdlLocator(os.path.dirname(path), os.path.basename(path)))
        except Exception:  # noqa: BLE001 - the generator reports the problem itself
            pass

    def parse_idl_file(locator, *args, **kwargs):
        # the result depends on the locator and, in older versions, on the
        # include paths given as the second argument
        key = None
        if not kwargs:
            try:
                key = (os.path.normpath(locator.get_absolute_path()), args)
            except AttributeError:
                key = None
        if key is not None and key in cache:
            return cache[key]
        idl_file = original(locator, *args, **kwargs)
        if key is not None:
            cache[key] = idl_file
        return idl_file

    rosidl_parser.parse_idl_file = parse_idl_file
    return len(cache)


def up_to_date(commands, inputs_file):
    """True when every output exists and is newer than every input.

    Used when the generators run while CMake configures: on a rebuild where
    no interface file changed, nothing is generated again."""
    try:
        with open(inputs_file, "r", encoding="utf-8") as f:
            inputs = [line.rstrip("\n") for line in f if line.strip()]
    except OSError:
        return False
    newest = 0.0
    for path in inputs:
        try:
            newest = max(newest, os.path.getmtime(path))
        except OSError:
            pass
    if not newest:
        return False
    for command in commands:
        for output in command.get("outputs", []):
            try:
                if os.path.getmtime(output) < newest:
                    return False
            except OSError:
                return False
    return True


def run_generator(command):
    """In a forked child: run one generator script. Never returns."""
    script = command["script"]
    argv = [script] + list(command["args"])
    name = generator_name(command)
    code = 0
    try:
        if command.get("directory"):
            os.chdir(command["directory"])
        # like an interpreter started with the script: the script's directory
        # is the first entry of sys.path
        sys.path[0] = os.path.dirname(script)
        sys.argv = list(argv)
        runpy.run_path(script, run_name="__main__")
    except SystemExit as exc:
        code = exc.code
        if code is None:
            code = 0
        elif not isinstance(code, int):
            traceback.print_exc()
            code = 1
    except BaseException:  # noqa: BLE001 - reported below
        traceback.print_exc()
        code = 1
    sys.stdout.flush()
    sys.stderr.flush()
    if code != 0:
        print("[rosidl_batch] {}: not successful in-process ({}), running it in a fresh "
              "interpreter as the stock build does".format(name, code), file=sys.stderr, flush=True)
        try:
            os.execv(sys.executable, [sys.executable] + argv)
        except OSError:
            traceback.print_exc()
            os._exit(127)
    os._exit(0)


def run_stage(commands, jobs, package):
    """Run commands in forked workers, at most jobs at a time; returns failures."""
    pending = list(commands)
    running = {}
    failures = 0
    while pending or running:
        while pending and len(running) < jobs:
            command = pending.pop(0)
            sys.stdout.flush()
            sys.stderr.flush()
            pid = os.fork()
            if pid == 0:
                run_generator(command)
            running[pid] = (command, time.monotonic())
        if not running:
            break
        pid, status = os.wait()
        command, started = running.pop(pid, (None, time.monotonic()))
        if command is None:
            continue
        name = generator_name(command)
        if status == 0:
            print("[rosidl_batch] {}: {:6.2f} s {}".format(package, time.monotonic() - started, name),
                  flush=True)
        else:
            failures += 1
            print("[rosidl_batch] {}: FAILED (status {}) {}".format(package, status, name),
                  file=sys.stderr, flush=True)
    return failures


def self_test():
    """The generators can run this way when processes can be forked and exec'd."""
    if not hasattr(os, "fork") or not hasattr(os, "execv"):
        print("[rosidl_batch] forking generators is not available on this system", file=sys.stderr)
        return 1
    pid = os.fork()
    if pid == 0:
        os._exit(0)
    _, status = os.waitpid(pid, 0)
    return status


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--commands", help="JSON file with the generator commands written by rosidl_batch.cmake")
    parser.add_argument("--package", default="", help="name of the interface package, for the log")
    parser.add_argument("--jobs", type=int, default=0,
                        help="generators running at the same time (default: one per generator)")
    parser.add_argument("--self-test", action="store_true", help="exit 0 when the generators can be run this way")
    parser.add_argument("--only",
                        help="run only these generators (the names of their scripts, separated by commas)")
    parser.add_argument("--skip",
                        help="run every generator but these (the names of their scripts, separated by commas)")
    parser.add_argument("--inputs",
                        help="file with one input of the generated code per line: with it, nothing is "
                             "generated when every output is newer than all of them")
    args = parser.parse_args(argv)

    if args.self_test:
        return self_test()
    if not args.commands:
        parser.error("--commands is required")
    with open(args.commands, "r", encoding="utf-8") as f:
        commands = json.load(f)
    if args.only or args.skip:
        # a part of the generators: the batch runs in two stages, the one that
        # writes the headers the others can compile against first
        only = set(args.only.split(",")) if args.only else None
        skip = set(args.skip.split(",")) if args.skip else set()
        commands = [c for c in commands
                    if (only is None or generator_name(c) in only) and generator_name(c) not in skip]
        if not commands:
            return 0
    for command in commands:
        if not os.path.exists(command["script"]):
            print("[rosidl_batch] {}: generator script not found: {}".format(args.package, command["script"]),
                  file=sys.stderr)
            return 1
    if not commands:
        return 0
    if args.inputs and up_to_date(commands, args.inputs):
        print("[rosidl_batch] {}: the generated files are up to date".format(args.package), flush=True)
        return 0

    parsed = parse_once(idl_files(commands))
    first = [c for c in commands if generator_name(c) == TYPE_DESCRIPTION]
    rest = [c for c in commands if generator_name(c) != TYPE_DESCRIPTION]
    rest.sort(key=lambda c: START_ORDER.index(generator_name(c))
              if generator_name(c) in START_ORDER else len(START_ORDER))
    jobs = args.jobs if args.jobs > 0 else len(rest)
    jobs = max(1, min(jobs, len(rest) + len(first)))
    print("[rosidl_batch] {}: {} generators, {} IDL files parsed once, {} at a time".format(
        args.package, len(commands), parsed, jobs), flush=True)

    failures = 0
    start = time.monotonic()
    if first:
        failures += run_stage(first, 1, args.package)
    failures += run_stage(rest, jobs, args.package)
    print("[rosidl_batch] {}: done in {:.2f} s{}".format(
        args.package, time.monotonic() - start, ", {} generator(s) failed".format(failures) if failures else ""),
        flush=True)
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
