#!/usr/bin/env python
# -*- coding: utf-8 -*-

#-----------------------------------------------------------------------------------------------------------------------
# INFO:
#-----------------------------------------------------------------------------------------------------------------------

"""
Author: Evan Hubinger
License: Apache 2.0
Description: Installer for cPyparsing.
"""

#-----------------------------------------------------------------------------------------------------------------------
# IMPORTS:
#-----------------------------------------------------------------------------------------------------------------------

from __future__ import print_function, absolute_import, unicode_literals, division

import sys
import re
import os.path
import glob
import time
import setuptools
import warnings
from setuptools.command.build_ext import build_ext

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from constants import (
    version,
    file_name,
    base_name,
    c_name,
    requirements,
    compiler_directives,
    freethreading_compiler_directives,
    stale_constants,
)

# (e.g. so that cPyparsing.__version__ can't disagree with the version on PyPI, which Coconut checks)
stale = stale_constants()
if stale:
    raise SystemExit(
        "cPyparsing: these lines in " + file_name + " are out of date: " + ", ".join(stale)
        + "; run 'python constants.py' to update them"
    )

#-----------------------------------------------------------------------------------------------------------------------
# BUILD:
#-----------------------------------------------------------------------------------------------------------------------


class build_ext_replacing_in_use(build_ext):
    """build_ext that can replace an extension module that's in use.

    An editable install ("pip install -e .") builds cPyparsing in place, overwriting the one from the
    previous build; on Windows, that fails if any process has that one loaded (e.g. an editor's
    language server, which may import it through Coconut), since Windows can't delete a loaded
    extension module. It can rename one, though, so we move it aside instead (to a name that
    can't be imported as cPyparsing and that .gitignore and "make clean" cover), and delete the
    ones we moved aside before once they're no longer in use."""

    def copy_file(self, infile, outfile, *args, **kwargs):
        if os.path.isfile(outfile):
            base, ext = os.path.splitext(outfile)
            for stale in glob.glob(base + ".stale-*" + ext):
                try:
                    os.remove(stale)
                except OSError:
                    pass
            try:
                os.remove(outfile)
            except OSError:
                stale = base + ".stale-" + str(int(time.time() * 1000)) + ext
                print("cPyparsing: couldn't delete " + outfile + " (is it in use?); moving it to " + stale)
                os.rename(outfile, stale)
        return build_ext.copy_file(self, infile, outfile, *args, **kwargs)


#-----------------------------------------------------------------------------------------------------------------------
# SETUP:
#-----------------------------------------------------------------------------------------------------------------------

try:
    from Cython.Build import cythonize
except ImportError:
    warnings.warn("cPyparsing couldn't find Cython; falling back to bundled cPyparsing.c")
    ext_modules = [setuptools.Extension(str(base_name), [str(c_name)])]
else:
    from Cython import __version__ as cython_version
    cython_version_match = re.match(r"(\d+)\.(\d+)", cython_version)
    if cython_version_match and tuple(int(part) for part in cython_version_match.groups()) >= (3, 1):
        compiler_directives = compiler_directives.copy()
        compiler_directives.update(freethreading_compiler_directives)
    ext_modules = cythonize(
        str(file_name),
        force=True,
        compiler_directives=compiler_directives,
    )

setuptools.setup(
    name=base_name,
    version=version,
    ext_modules=ext_modules,
    cmdclass={"build_ext": build_ext_replacing_in_use},
    packages=setuptools.find_packages(exclude=[
        "tests",
    ]),
    setup_requires=requirements,
    include_package_data=True,
    zip_safe=False,
    description="Cython implementation of PyParsing for use in Coconut.",
    long_description="""
See cPyparsing's GitHub_ for more information.

.. _GitHub: https://github.com/evhub/cpyparsing
""",
    url="https://github.com/evhub/cpyparsing",
    author="Evan Hubinger",
    author_email="evanjhub@gmail.com",
    license="Apache-2.0",
    classifiers=[
        'Development Status :: 5 - Production/Stable',
        'Intended Audience :: Developers',
        'Intended Audience :: Information Technology',
        'Operating System :: OS Independent',
        'Programming Language :: Python',
        'Programming Language :: Python :: 2',
        'Programming Language :: Python :: 2.6',
        'Programming Language :: Python :: 2.7',
        'Programming Language :: Python :: 3',
        'Programming Language :: Python :: 3.3',
        'Programming Language :: Python :: 3.4',
        'Programming Language :: Python :: 3.5',
        'Programming Language :: Python :: 3.6',
        'Programming Language :: Python :: 3.7',
        'Programming Language :: Python :: 3.8',
        'Programming Language :: Python :: 3.9',
        'Programming Language :: Python :: 3.10',
        'Programming Language :: Python :: 3.11',
    ],
)
