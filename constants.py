#!/usr/bin/env python
# -*- coding: utf-8 -*-

#-----------------------------------------------------------------------------------------------------------------------
# INFO:
#-----------------------------------------------------------------------------------------------------------------------

"""
Author: Evan Hubinger
License: Apache 2.0
Description: Constants for cPyparsing.
"""

#-----------------------------------------------------------------------------------------------------------------------
# IMPORTS:
#-----------------------------------------------------------------------------------------------------------------------

from __future__ import print_function, absolute_import, unicode_literals, division

import os.path
from io import open
import time
from warnings import warn

# -----------------------------------------------------------------------------------------------------------------------
# UTILITIES:
# -----------------------------------------------------------------------------------------------------------------------


def get_bool_env_var(env_var, default=None):
    """Get a boolean from an environment variable."""
    boolstr = os.getenv(env_var, "").lower()
    if boolstr in ("true", "yes", "on", "1", "t"):
        return True
    elif boolstr in ("false", "no", "off", "0", "f"):
        return False
    else:
        if boolstr not in ("", "none", "default"):
            warn("{env_var} has invalid value {value!r} (defaulting to {default})".format(env_var=env_var, value=os.getenv(env_var), default=default))
        return default


#-----------------------------------------------------------------------------------------------------------------------
# BASE CONSTANTS:
#-----------------------------------------------------------------------------------------------------------------------

# to release a new version, bump development_version, run "python constants.py" to update cPyparsing.pyx
#  (setup.py refuses to build when cPyparsing.pyx's __version__ doesn't match), and merge to master: the Build
#  workflow (.github/workflows/build-wheels.yml) then publishes it to PyPI and creates the GitHub release
pyparsing_version = "2.4.7"

# any incompatibility with prior Coconut versions must lead
#  to a major or minor version increment
development_version = "2.4.7"

wrap_call_line = "                ret = func(*args[limit[0]:])"

file_name = "cPyparsing.pyx"

requirements = [
    "cython>=0.29.21",
]

debug_mode = get_bool_env_var("CPYPARSING_DEBUG")

base_compiler_directives = {
    "language_level": 3,
    "overflowcheck": True,
    "cdivision": True,
    "cpow": True,
    "infer_types": True,
    "embedsignature": True,
    "c_api_binop_methods": True,
}

# (Cython 3.1+ only) declare that cPyparsing can run without the GIL on free-threaded Python,
#  which otherwise re-enables the GIL when it's imported; note that, as with pyparsing,
#  only one thread can parse at a time (e.g. since the packrat cache is global)
freethreading_compiler_directives = {
    "freethreading_compatible": True,
}

debug_compiler_directives = {
    "profile": True,
    "emit_code_comments": True,
}

#-----------------------------------------------------------------------------------------------------------------------
# DERIVED CONSTANTS:
#--------------------------------------------------------------------------

compiler_directives = base_compiler_directives.copy()
if debug_mode:
    warn("CPYPARSING_DEBUG mode enabled, using debug compilation parameters")
    compiler_directives.update(debug_compiler_directives)

version = pyparsing_version + "." + development_version

base_name = os.path.splitext(file_name)[0]
c_name = base_name + ".c"

version_time = time.strftime("%d %b %Y %H:%M", time.gmtime()) + " UTC"

#-----------------------------------------------------------------------------------------------------------------------
# UPDATE FILE:
#-----------------------------------------------------------------------------------------------------------------------

def updated_lines(lines):
    """Return the lines of the main Cython file with its constants updated, other than __versionTime__."""
    wrap_call_line_num = None
    for i, line in enumerate(lines):
        if line.startswith(wrap_call_line):
            wrap_call_line_num = i + 1
    if wrap_call_line_num is None:
        raise IOError("failed to find " + repr(wrap_call_line) + " in " + file_name)

    new_lines = []
    seen_version = False
    for line in lines:
        if line.startswith("__version__ ="):
            line = '__version__ = "' + version + '"\n'
            if seen_version:
                raise IOError("repeated __version__ in " + file_name)
            seen_version = True
        elif line.startswith("_FILE_NAME ="):
            line = '_FILE_NAME = "' + file_name + '"\n'
        elif line.startswith("_WRAP_CALL_LINE_NUM ="):
            line = "_WRAP_CALL_LINE_NUM = " + repr(wrap_call_line_num) + "\n"
        new_lines.append(line)
    if not seen_version:
        raise IOError("failed to find __version__ in " + file_name)
    return new_lines


def read_lines():
    """Read the lines of the main Cython file."""
    with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), file_name), "r", encoding="utf-8") as f:
        return f.readlines()


def stale_constants():
    """Return the lines in the main Cython file whose constants need updating by running constants.py."""
    lines = read_lines()
    return [line.strip() for line, new_line in zip(lines, updated_lines(lines)) if line != new_line]


def update_file():
    """Update constants in main Cython file."""

    print("Updating " + file_name + " constants...")
    new_lines = []
    for line in updated_lines(read_lines()):
        if line.startswith("__versionTime__ ="):
            line = '__versionTime__ = "' + version_time + '"\n'
        new_lines.append(line)

    with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), file_name), "w", encoding="utf-8") as f:
        f.write("".join(new_lines))

    print("Constants in " + file_name + " updated.")


if __name__ == "__main__":
    update_file()
