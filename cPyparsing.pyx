# -*- coding: utf-8 -*-

#-----------------------------------------------------------------------------------------------------------------------
# INFO:
#-----------------------------------------------------------------------------------------------------------------------

"""
cPyparsing is an alternative implementation of pyparsing in Cython.

cPyparsing is a module by Evan Hubinger released under the Apache 2.0 license.

cPyparsing is based on pyparsing; copyright notice included below:

Copyright (c) 2003-2019  Paul T. McGuire

Permission is hereby granted, free of charge, to any person obtaining
a copy of this software and associated documentation files (the
"Software"), to deal in the Software without restriction, including
without limitation the rights to use, copy, modify, merge, publish,
distribute, sublicense, and/or sell copies of the Software, and to
permit persons to whom the Software is furnished to do so, subject to
the following conditions:

The above copyright notice and this permission notice shall be
included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY
CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT,
TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE
SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
"""

#-----------------------------------------------------------------------------------------------------------------------
# CONSTANTS:
#-----------------------------------------------------------------------------------------------------------------------

# [CPYPARSING] automatically updated by constants.py prior to compilation
__version__ = "2.4.7.2.6.0"
__versionTime__ = "22 Dec 2026 12:46 UTC"
_FILE_NAME = "cPyparsing.pyx"
_WRAP_CALL_LINE_NUM = 1850

# [CPYPARSING] author
__author__ = "Evan Hubinger <evanjhub@gmail.com>"

# [CPYPARSING] store python builtins
py_str = str
py_repr = repr

#-----------------------------------------------------------------------------------------------------------------------
# PYPARSING:
#-----------------------------------------------------------------------------------------------------------------------

# [CPYPARSING] C-level helpers
cimport cython
from cpython.list cimport PyList_GET_SIZE
from cpython.object cimport PyObject
from cpython.ref cimport Py_XDECREF

cdef extern from *:
    """
    /* call base's tp_new on type with the given args tuple and no kwargs (i.e. base.__new__(type, *args)) */
    static CYTHON_INLINE PyObject *_cPyparsing_tp_new_of(PyObject *base, PyObject *type, PyObject *args) {
        return ((PyTypeObject *)base)->tp_new((PyTypeObject *)type, args, NULL);
    }
    /* whether a and b have the same tp_new */
    #define _cPyparsing_same_tp_new(a, b) (((PyTypeObject *)(a))->tp_new == ((PyTypeObject *)(b))->tp_new)
    """
    object _cPyparsing_tp_new_of(object base, object type, object args)
    bint _cPyparsing_same_tp_new(object a, object b)

# [CPYPARSING] C-level references to classes used in hot paths (avoids module dict
#  lookups), each set as soon as the corresponding class is defined
cdef object _ParserElement_cls = None
cdef object _ParseResults_cls = None
cdef object _UnboundedCache_cls = None
cdef object _ParseBaseException_cls = None
cdef object _ParseException_cls = None
cdef object _ParseFatalException_cls = None
cdef object _ParseSyntaxException_cls = None

import string
from weakref import ref as wkref
import copy
import sys
import warnings
import re
# [CPYPARSING] fix sre_constants deprecation
if sys.version_info >= (3, 11):
    sre_constants = re
else:
    import sre_constants
import collections
import pprint
import traceback
import types
from datetime import datetime
from operator import itemgetter
import itertools
# [CPYPARSING] import update_wrapper
from functools import wraps, update_wrapper
from contextlib import contextmanager
# [CPYPARSING] import commonprefix
from os.path import commonprefix
# [CPYPARSING] import defaultdict
from collections import defaultdict

try:
    # Python 3
    from itertools import filterfalse
except ImportError:
    from itertools import ifilterfalse as filterfalse

try:
    from _thread import RLock
except ImportError:
    from threading import RLock

try:
    # Python 3
    from collections.abc import Iterable
    from collections.abc import MutableMapping, Mapping
except ImportError:
    # Python 2.7
    from collections import Iterable
    from collections import MutableMapping, Mapping

try:
    from collections import OrderedDict as _OrderedDict
except ImportError:
    try:
        from ordereddict import OrderedDict as _OrderedDict
    except ImportError:
        _OrderedDict = None

try:
    from types import SimpleNamespace
except ImportError:
    class SimpleNamespace: pass

# version compatibility configuration
__compat__ = SimpleNamespace()
__compat__.__doc__ = """
    A cross-version compatibility configuration for pyparsing features that will be
    released in a future version. By setting values in this configuration to True,
    those features can be enabled in prior versions for compatibility development
    and testing.

     - collect_all_And_tokens - flag to enable fix for Issue #63 that fixes erroneous grouping
       of results names when an And expression is nested within an Or or MatchFirst; set to
       True to enable bugfix released in pyparsing 2.3.0, or False to preserve
       pre-2.3.0 handling of named results
"""
__compat__.collect_all_And_tokens = True

__diag__ = SimpleNamespace()
__diag__.__doc__ = """
Diagnostic configuration (all default to False)
     - warn_multiple_tokens_in_named_alternation - flag to enable warnings when a results
       name is defined on a MatchFirst or Or expression with one or more And subexpressions
       (only warns if __compat__.collect_all_And_tokens is False)
     - warn_ungrouped_named_tokens_in_collection - flag to enable warnings when a results
       name is defined on a containing expression with ungrouped subexpressions that also
       have results names
     - warn_name_set_on_empty_Forward - flag to enable warnings whan a Forward is defined
       with a results name, but has no contents defined
     - warn_on_multiple_string_args_to_oneof - flag to enable warnings whan oneOf is
       incorrectly called with multiple str arguments
     - enable_debug_on_named_expressions - flag to auto-enable debug on all subsequent
       calls to ParserElement.setName()
"""
__diag__.warn_multiple_tokens_in_named_alternation = False
__diag__.warn_ungrouped_named_tokens_in_collection = False
__diag__.warn_name_set_on_empty_Forward = False
__diag__.warn_on_multiple_string_args_to_oneof = False
# [CPYPARSING] add warn_on_incremental_multiline_regex
__diag__.warn_on_incremental_multiline_regex = False
# [CPYPARSING] add warn_on_undefined_ParseResults_name
__diag__.warn_on_undefined_ParseResults_name = False
__diag__.enable_debug_on_named_expressions = False
__diag__._all_names = [nm for nm in vars(__diag__) if nm.startswith("enable_") or nm.startswith("warn_")]

def _enable_all_warnings():
    # [CPYPARSING] use generic implementation
    for name in __diag__._all_names:
        if name.startswith("warn_"):
            setattr(__diag__, name, True)
__diag__.enable_all_warnings = _enable_all_warnings


__all__ = ['__version__', '__versionTime__', '__author__', '__compat__', '__diag__',
           'And', 'CaselessKeyword', 'CaselessLiteral', 'CharsNotIn', 'Combine', 'Dict', 'Each', 'Empty',
           'FollowedBy', 'Forward', 'GoToColumn', 'Group', 'Keyword', 'LineEnd', 'LineStart', 'Literal',
           'PrecededBy', 'MatchFirst', 'NoMatch', 'NotAny', 'OneOrMore', 'OnlyOnce', 'Optional', 'Or',
           'ParseBaseException', 'ParseElementEnhance', 'ParseException', 'ParseExpression', 'ParseFatalException',
           'ParseResults', 'ParseSyntaxException', 'ParserElement', 'QuotedString', 'RecursiveGrammarException',
           'Regex', 'SkipTo', 'StringEnd', 'StringStart', 'Suppress', 'Token', 'TokenConverter',
           'White', 'Word', 'WordEnd', 'WordStart', 'ZeroOrMore', 'Char',
           'alphanums', 'alphas', 'alphas8bit', 'anyCloseTag', 'anyOpenTag', 'cStyleComment', 'col',
           'commaSeparatedList', 'commonHTMLEntity', 'countedArray', 'cppStyleComment', 'dblQuotedString',
           'dblSlashComment', 'delimitedList', 'dictOf', 'downcaseTokens', 'empty', 'hexnums',
           'htmlComment', 'javaStyleComment', 'line', 'lineEnd', 'lineStart', 'lineno',
           'makeHTMLTags', 'makeXMLTags', 'matchOnlyAtCol', 'matchPreviousExpr', 'matchPreviousLiteral',
           'nestedExpr', 'nullDebugAction', 'nums', 'oneOf', 'opAssoc', 'operatorPrecedence', 'printables',
           'punc8bit', 'pythonStyleComment', 'quotedString', 'removeQuotes', 'replaceHTMLEntity',
           'replaceWith', 'restOfLine', 'sglQuotedString', 'srange', 'stringEnd',
           'stringStart', 'traceParseAction', 'unicodeString', 'upcaseTokens', 'withAttribute',
           'indentedBlock', 'originalTextFor', 'ungroup', 'infixNotation', 'locatedExpr', 'withClass',
           'CloseMatch', 'tokenMap', 'pyparsing_common', 'pyparsing_unicode', 'unicode_set',
           'conditionAsParseAction', 're',
           ]

system_version = tuple(sys.version_info)[:3]
PY_3 = system_version[0] == 3
if PY_3:
    _MAX_INT = sys.maxsize
    basestring = str
    unichr = chr
    unicode = str
    _ustr = str

    # build list of single arg builtins, that can be used as parse actions
    singleArgBuiltins = [sum, len, sorted, reversed, list, tuple, set, any, all, min, max]

else:
    _MAX_INT = sys.maxint
    range = xrange

    # [CPYPARSING] repr logic
    def repr(obj):
        if isinstance(obj, unicode):
            return py_repr(obj).lstrip("u")
        else:
            return py_repr(obj)

    # [CPYPARSING] _ustr logic
    str = unicode
    def _ustr(obj):
        if isinstance(obj, py_str):
            obj = obj.decode("utf8")
        return unicode(obj)

    # build list of single arg builtins, tolerant of Python version, that can be used as parse actions
    singleArgBuiltins = []
    import __builtin__

    for fname in "sum len sorted reversed list tuple set any all min max".split():
        try:
            singleArgBuiltins.append(getattr(__builtin__, fname))
        except AttributeError:
            continue

# [CPYPARSING] custom list_str
def list_str(l):
    return "[" + ", ".join(repr(x) for x in l) + "]"

_generatorType = type((y for y in range(1)))

def _xml_escape(data):
    """Escape &, <, >, ", ', etc. in a string of data."""

    # ampersand must be replaced first
    from_symbols = '&><"\''
    to_symbols = ('&' + s + ';' for s in "amp gt lt quot apos".split())
    for from_, to_ in zip(from_symbols, to_symbols):
        data = data.replace(from_, to_)
    return data

alphas = string.ascii_uppercase + string.ascii_lowercase
nums = "0123456789"
hexnums = nums + "ABCDEFabcdef"
alphanums = alphas + nums
_bslash = chr(92)
printables = "".join(c for c in string.printable if c not in string.whitespace)


def conditionAsParseAction(fn, message=None, fatal=False):
    msg = message if message is not None else "failed user-defined condition"
    exc_type = ParseFatalException if fatal else ParseException
    fn = _trim_arity(fn)

    @wraps(fn)
    def pa(s, l, t):
        if not bool(fn(s, l, t)):
            raise exc_type(s, l, msg)

    return pa

class ParseBaseException(Exception):
    """base exception class for all parsing runtime exceptions"""
    # [CPYPARSING] add slots
    __slots__ = ("loc", "msg", "pstr", "parserElement", "args")

    # Performance tuning: we construct a *lot* of these, so keep this
    # constructor as small and fast as possible
    def __init__(self, pstr, loc=0, msg=None, elem=None):
        self.loc = loc
        if msg is None:
            self.msg = pstr
            self.pstr = ""
        else:
            self.msg = msg
            self.pstr = pstr
        self.parserElement = elem
        self.args = (pstr, loc, msg)

    @classmethod
    def _from_exception(cls, pe):
        """
        internal factory method to simplify creating one type of ParseException
        from another - avoids having __init__ signature conflicts among subclasses
        """
        return cls(pe.pstr, pe.loc, pe.msg, pe.parserElement)

    def __getattr__(self, aname):
        """supported attributes by name are:
           - lineno - returns the line number of the exception text
           - col - returns the column number of the exception text
           - line - returns the line containing the exception text
        """
        if aname == "lineno":
            return lineno(self.loc, self.pstr)
        elif aname in ("col", "column"):
            return col(self.loc, self.pstr)
        elif aname == "line":
            return line(self.loc, self.pstr)
        else:
            raise AttributeError(aname)

    def __str__(self):
        if self.pstr:
            if self.loc >= len(self.pstr):
                foundstr = ', found end of text'
            else:
                foundstr = (', found %r' % self.pstr[self.loc:self.loc + 1]).replace(r'\\', '\\')
        else:
            foundstr = ''
        return ("%s%s  (at char %d), (line:%d, col:%d)" %
                   (self.msg, foundstr, self.loc, self.lineno, self.column))
    def __repr__(self):
        return _ustr(self)
    def markInputline(self, markerString=">!<"):
        """Extracts the exception line from the input string, and marks
           the location of the exception with a special symbol.
        """
        line_str = self.line
        line_column = self.column - 1
        if markerString:
            line_str = "".join((line_str[:line_column],
                                markerString, line_str[line_column:]))
        return line_str.strip()
    def __dir__(self):
        return "lineno col line".split() + dir(type(self))

class ParseException(ParseBaseException):
    """
    Exception thrown when parse expressions don't match class;
    supported attributes by name are:
    - lineno - returns the line number of the exception text
    - col - returns the column number of the exception text
    - line - returns the line containing the exception text

    Example::

        try:
            Word(nums).setName("integer").parseString("ABC")
        except ParseException as pe:
            print(pe)
            print("column: {}".format(pe.col))

    prints::

       Expected integer (at char 0), (line:1, col:1)
        column: 1

    """
    # [CPYPARSING] add slots
    __slots__ = ()

    @staticmethod
    def explain(exc, depth=16):
        """
        Method to take an exception and translate the Python internal traceback into a list
        of the pyparsing expressions that caused the exception to be raised.

        Parameters:

         - exc - exception raised during parsing (need not be a ParseException, in support
           of Python exceptions that might be raised in a parse action)
         - depth (default=16) - number of levels back in the stack trace to list expression
           and function names; if None, the full stack trace names will be listed; if 0, only
           the failing input line, marker, and exception string will be shown

        Returns a multi-line string listing the ParserElements and/or function names in the
        exception's stack trace.

        Note: the diagnostic output will include string representations of the expressions
        that failed to parse. These representations will be more helpful if you use `setName` to
        give identifiable names to your expressions. Otherwise they will use the default string
        forms, which may be cryptic to read.

        explain() is only supported under Python 3.
        """
        import inspect

        if depth is None:
            depth = sys.getrecursionlimit()
        ret = []
        if isinstance(exc, ParseBaseException):
            ret.append(exc.line)
            ret.append(' ' * (exc.col - 1) + '^')
        ret.append("{0}: {1}".format(type(exc).__name__, exc))

        if depth > 0:
            callers = inspect.getinnerframes(exc.__traceback__, context=depth)
            seen = set()
            for i, ff in enumerate(callers[-depth:]):
                frm = ff[0]

                f_self = frm.f_locals.get('self', None)
                if isinstance(f_self, ParserElement):
                    if frm.f_code.co_name not in ('parseImpl', '_parseNoCache'):
                        continue
                    if f_self in seen:
                        continue
                    seen.add(f_self)

                    self_type = type(f_self)
                    ret.append("{0}.{1} - {2}".format(self_type.__module__,
                                                      self_type.__name__,
                                                      f_self))
                elif f_self is not None:
                    self_type = type(f_self)
                    ret.append("{0}.{1}".format(self_type.__module__,
                                                self_type.__name__))
                else:
                    code = frm.f_code
                    if code.co_name in ('wrapper', '<module>'):
                        continue

                    ret.append("{0}".format(code.co_name))

                depth -= 1
                if not depth:
                    break

        return '\n'.join(ret)


class ParseFatalException(ParseBaseException):
    """user-throwable exception thrown when inconsistent parse content
       is found; stops all parsing immediately"""
    # [CPYPARSING] add slots
    __slots__ = ()
    pass

class ParseSyntaxException(ParseFatalException):
    """just like :class:`ParseFatalException`, but thrown internally
    when an :class:`ErrorStop<And._ErrorStop>` ('-' operator) indicates
    that parsing is to stop immediately because an unbacktrackable
    syntax error has been found.
    """
    # [CPYPARSING] add slots
    __slots__ = ()
    pass

# [CPYPARSING] fast creation and copying of ParseBaseExceptions
cdef tuple _empty_tuple = ()

cdef extern from *:
    """
    #ifdef Py_T_OBJECT_EX
      #define _cPyparsing_T_OBJECT_EX Py_T_OBJECT_EX
      #define _cPyparsing_READONLY Py_READONLY
    #else
      #include "structmember.h"
      #define _cPyparsing_T_OBJECT_EX T_OBJECT_EX
      #define _cPyparsing_READONLY READONLY
    #endif
    /* offset of the slot implemented by the given member descriptor, or -1 if unavailable */
    static Py_ssize_t _cPyparsing_slot_offset(PyObject *descr) {
    #if CYTHON_COMPILING_IN_CPYTHON
        PyMemberDef *m;
        if (Py_TYPE(descr) != &PyMemberDescr_Type) return -1;
        m = ((PyMemberDescrObject *)descr)->d_member;
        if (m->type != _cPyparsing_T_OBJECT_EX || (m->flags & _cPyparsing_READONLY) || m->offset <= 0) return -1;
        return m->offset;
    #else
        (void)descr;
        return -1;
    #endif
    }
    /* borrowed reference to the value of the slot at the given offset, or NULL if unset */
    #define _cPyparsing_slot_get(obj, off) (*(PyObject **)((char *)(obj) + (off)))
    /* set the slot at the given offset to val */
    static CYTHON_INLINE void _cPyparsing_slot_set(PyObject *obj, Py_ssize_t off, PyObject *val) {
        PyObject **p = (PyObject **)((char *)obj + off);
        PyObject *old = *p;
        Py_INCREF(val);
        *p = val;
        Py_XDECREF(old);
    }
    """
    Py_ssize_t _cPyparsing_slot_offset(object descr)
    PyObject* _cPyparsing_slot_get(object obj, Py_ssize_t off)
    void _cPyparsing_slot_set(object obj, Py_ssize_t off, object val)

_ParseBaseException_cls = ParseBaseException
_ParseException_cls = ParseException
_ParseFatalException_cls = ParseFatalException
_ParseSyntaxException_cls = ParseSyntaxException
_ParseBaseException_init = ParseBaseException.__dict__["__init__"]

# offsets of the ParseBaseException slots, if we can access them directly
cdef Py_ssize_t _pbe_loc_off = _cPyparsing_slot_offset(ParseBaseException.__dict__["loc"])
cdef Py_ssize_t _pbe_msg_off = _cPyparsing_slot_offset(ParseBaseException.__dict__["msg"])
cdef Py_ssize_t _pbe_pstr_off = _cPyparsing_slot_offset(ParseBaseException.__dict__["pstr"])
cdef Py_ssize_t _pbe_elem_off = _cPyparsing_slot_offset(ParseBaseException.__dict__["parserElement"])
cdef Py_ssize_t _pbe_args_off = _cPyparsing_slot_offset(ParseBaseException.__dict__["args"])
cdef bint _pbe_fast_slots = (
    _pbe_loc_off > 0
    and _pbe_msg_off > 0
    and _pbe_pstr_off > 0
    and _pbe_elem_off > 0
    and _pbe_args_off > 0
    # the subclasses must not have any slots of their own
    and ParseException.__dict__.get("__slots__", None) == ()
    and ParseFatalException.__dict__.get("__slots__", None) == ()
    and ParseSyntaxException.__dict__.get("__slots__", None) == ()
)

cdef inline bint _is_base_parse_exc_type(exc_type):
    """Whether exc_type is one of cPyparsing's own ParseBaseException classes."""
    return (
        exc_type is _ParseException_cls
        or exc_type is _ParseBaseException_cls
        or exc_type is _ParseFatalException_cls
        or exc_type is _ParseSyntaxException_cls
    )

cdef object _new_ParseException(pstr, loc, msg, elem):
    """Equivalent to ParseException(pstr, loc, msg, elem)."""
    cls = _ParseException_cls
    if not (
        _pbe_fast_slots
        and _cPyparsing_same_tp_new(cls, Exception)
        and cls.__init__ is _ParseBaseException_init
    ):
        return cls(pstr, loc, msg, elem)
    # same as type.__call__: tp_new with the call args, then ParseBaseException.__init__
    call_args = (pstr, loc, msg, elem)
    exc = _cPyparsing_tp_new_of(cls, cls, call_args)
    _cPyparsing_slot_set(exc, _pbe_loc_off, loc)
    if msg is None:
        _cPyparsing_slot_set(exc, _pbe_msg_off, pstr)
        _cPyparsing_slot_set(exc, _pbe_pstr_off, "")
    else:
        _cPyparsing_slot_set(exc, _pbe_msg_off, msg)
        _cPyparsing_slot_set(exc, _pbe_pstr_off, pstr)
    _cPyparsing_slot_set(exc, _pbe_elem_off, elem)
    _cPyparsing_slot_set(exc, _pbe_args_off, (pstr, loc, msg))
    return exc

cdef _cache_parse_exception(cache, lookup, exc):
    """Cache the ParseBaseException exc as the result of lookup.

    A plain ParseException about the string being parsed (almost every failure) is cached as just its
    msg if it's at the location being parsed, or else its (loc, msg), which is all a cache hit needs to
    make it again (see ParserElement._parseCache), since a whole copy of it takes several times the memory
    (which adds up for long statements, where most of the cache is failures). Anything else is cached as
    a copy of it without its traceback."""
    cdef PyObject* exc_loc
    cdef PyObject* exc_msg
    cdef PyObject* exc_pstr
    if type(exc) is _ParseException_cls:
        if _pbe_fast_slots:
            exc_loc = _cPyparsing_slot_get(exc, _pbe_loc_off)
            exc_msg = _cPyparsing_slot_get(exc, _pbe_msg_off)
            exc_pstr = _cPyparsing_slot_get(exc, _pbe_pstr_off)
            if (
                exc_loc is not NULL and exc_msg is not NULL and exc_pstr is not NULL
                and <object>exc_pstr is lookup[1]
                and type(<object>exc_msg) is str
            ):
                if <object>exc_loc == lookup[2]:
                    _cache_set(cache, lookup, <object>exc_msg)
                else:
                    _cache_set(cache, lookup, (<object>exc_loc, <object>exc_msg))
                return
        elif exc.pstr is lookup[1] and type(exc.msg) is str:
            if exc.loc == lookup[2]:
                _cache_set(cache, lookup, exc.msg)
            else:
                _cache_set(cache, lookup, (exc.loc, exc.msg))
            return
    _cache_set(cache, lookup, _copy_parse_exception(exc))

# [CPYPARSING] the highest loc that the current call to ParserElement._parseIncremental, any parse it's done, and any
#  parse whose result it's reused, started at in the string being parsed (which incremental mode caches as an offset
#  from the call's loc, so that reusing a result can count all the parses that made it), the string it's in (to tell
#  a parse of the same string apart from a parse of another string inside of a parse action), and the highest loc
#  that the calls parsing that string that have ended since the outermost one that's going on started got to (see
#  getIncrementalHighestLoc)
cdef Py_ssize_t _incremental_highest_loc = 0
cdef object _incremental_highest_instring = None
cdef Py_ssize_t _incremental_running_highest_loc = 0

cdef _set_incremental_highest_instring(instring):
    """Set _incremental_highest_instring, which other threads could be using."""
    global _incremental_highest_instring
    _lock()
    old_instring = _incremental_highest_instring
    _incremental_highest_instring = instring
    _unlock()
    _keep_for_readers(old_instring)

cdef _end_incremental_highest_loc(instring, outer_highest_instring, Py_ssize_t outer_highest_loc, Py_ssize_t outer_running_highest_loc):
    """Go back to tracking the highest loc parsed at in the parse that called the one that's ending (see
    _incremental_highest_loc), which got as high as this one did if it's parsing the same string, or else record how
    high parsing instring got, since the outermost call parsing it is ending."""
    global _incremental_highest_loc, _incremental_running_highest_loc
    cdef Py_ssize_t running_highest_loc
    if _incremental_highest_loc > _incremental_running_highest_loc:
        _incremental_running_highest_loc = _incremental_highest_loc
    if outer_highest_instring is instring:
        if outer_highest_loc > _incremental_highest_loc:
            _incremental_highest_loc = outer_highest_loc
    else:
        running_highest_loc = _incremental_running_highest_loc
        _set_incremental_highest_instring(outer_highest_instring)
        _incremental_highest_loc = outer_highest_loc
        _incremental_running_highest_loc = outer_running_highest_loc
        highest_locs = _ParserElement_cls._incremental_highest_locs
        recorded_highest_loc = highest_locs.get(instring)
        if recorded_highest_loc is None or running_highest_loc > recorded_highest_loc:
            highest_locs[instring] = running_highest_loc

cdef extern from *:
    """
    /* length of the longest common prefix (or suffix if from_end) of a and b,
       or -1 if a and b aren't both exact str objects we can read directly */
    static Py_ssize_t _cPyparsing_common_affix_len(PyObject *a, PyObject *b, int from_end) {
    #if PY_MAJOR_VERSION >= 3 && CYTHON_COMPILING_IN_CPYTHON
        Py_ssize_t len_a, len_b, n, i;
        int kind_a, kind_b;
        const void *data_a, *data_b;
        if (!PyUnicode_CheckExact(a) || !PyUnicode_CheckExact(b)) return -1;
      #if PY_VERSION_HEX < 0x030C0000
        if (PyUnicode_READY(a) < 0 || PyUnicode_READY(b) < 0) { PyErr_Clear(); return -1; }
      #endif
        len_a = PyUnicode_GET_LENGTH(a);
        len_b = PyUnicode_GET_LENGTH(b);
        n = len_a < len_b ? len_a : len_b;
        kind_a = PyUnicode_KIND(a);
        kind_b = PyUnicode_KIND(b);
        data_a = PyUnicode_DATA(a);
        data_b = PyUnicode_DATA(b);
        if (!from_end && kind_a == kind_b && kind_a == PyUnicode_1BYTE_KIND) {
            const Py_UCS1 *pa = (const Py_UCS1 *)data_a, *pb = (const Py_UCS1 *)data_b;
            for (i = 0; i < n && pa[i] == pb[i]; i++);
        } else if (from_end && kind_a == kind_b && kind_a == PyUnicode_1BYTE_KIND) {
            const Py_UCS1 *pa = (const Py_UCS1 *)data_a + len_a, *pb = (const Py_UCS1 *)data_b + len_b;
            for (i = 0; i < n && pa[-1 - i] == pb[-1 - i]; i++);
        } else if (!from_end) {
            for (i = 0; i < n && PyUnicode_READ(kind_a, data_a, i) == PyUnicode_READ(kind_b, data_b, i); i++);
        } else {
            for (i = 0; i < n && PyUnicode_READ(kind_a, data_a, len_a - 1 - i) == PyUnicode_READ(kind_b, data_b, len_b - 1 - i); i++);
        }
        return i;
    #else
        (void)a; (void)b; (void)from_end;
        return -1;
    #endif
    }
    """
    Py_ssize_t _cPyparsing_common_affix_len(object a, object b, int from_end)

cdef object _common_prefix_len(instring, other_instring):
    """Equivalent to len(commonprefix([instring, other_instring]))."""
    cdef Py_ssize_t prefix_len = _cPyparsing_common_affix_len(instring, other_instring, 0)
    if prefix_len >= 0:
        return prefix_len
    return len(commonprefix([instring, other_instring]))

cdef object _common_suffix_len(instring, other_instring):
    """Equivalent to len(commonprefix([instring[::-1], other_instring[::-1]]))."""
    cdef Py_ssize_t suffix_len = _cPyparsing_common_affix_len(instring, other_instring, 1)
    if suffix_len >= 0:
        return suffix_len
    return len(commonprefix([instring[::-1], other_instring[::-1]]))

cdef object _copy_parse_exception(pe):
    """Copy the given ParseBaseException without its traceback or parserElement."""
    cdef PyObject* pe_loc
    cdef PyObject* pe_msg
    cdef PyObject* pe_pstr
    cdef PyObject* pe_args
    # equivalent to pe.__class__.__new__(pe.__class__) but without the attribute lookups
    exc_type = type(pe)
    cache_exc = _cPyparsing_tp_new_of(exc_type, exc_type, _empty_tuple)
    if _pbe_fast_slots and _is_base_parse_exc_type(exc_type):
        pe_loc = _cPyparsing_slot_get(pe, _pbe_loc_off)
        pe_msg = _cPyparsing_slot_get(pe, _pbe_msg_off)
        pe_pstr = _cPyparsing_slot_get(pe, _pbe_pstr_off)
        pe_args = _cPyparsing_slot_get(pe, _pbe_args_off)
        if pe_loc is not NULL and pe_msg is not NULL and pe_pstr is not NULL and pe_args is not NULL:
            _cPyparsing_slot_set(cache_exc, _pbe_loc_off, <object>pe_loc)
            _cPyparsing_slot_set(cache_exc, _pbe_msg_off, <object>pe_msg)
            _cPyparsing_slot_set(cache_exc, _pbe_pstr_off, <object>pe_pstr)
            _cPyparsing_slot_set(cache_exc, _pbe_elem_off, None)
            _cPyparsing_slot_set(cache_exc, _pbe_args_off, <object>pe_args)
            return cache_exc
    cache_exc.loc = pe.loc
    cache_exc.msg = pe.msg
    cache_exc.pstr = pe.pstr
    cache_exc.parserElement = None
    cache_exc.args = pe.args
    return cache_exc

#~ class ReparseException(ParseBaseException):
    #~ """Experimental class - parse actions can raise this exception to cause
       #~ pyparsing to reparse the input string:
        #~ - with a modified input string, and/or
        #~ - with a modified start location
       #~ Set the values of the ReparseException in the constructor, and raise the
       #~ exception in a parse action to cause pyparsing to use the new string/location.
       #~ Setting the values as None causes no change to be made.
       #~ """
    #~ def __init_( self, newstring, restartLoc ):
        #~ self.newParseText = newstring
        #~ self.reparseLoc = restartLoc

class RecursiveGrammarException(Exception):
    """exception thrown by :class:`ParserElement.validate` if the
    grammar could be improperly recursive
    """
    def __init__(self, parseElementList):
        self.parseElementTrace = parseElementList

    def __str__(self):
        return "RecursiveGrammarException: %s" % self.parseElementTrace


# # [CPYPARINSG] add returns_excs
# class returns_excs(object):
#     def __init__(self, safe_func):
#         try:
#             update_wrapper(self, safe_func)
#         except AttributeError:
#             pass
#         self.safe_func = safe_func

#     def __get__(self, obj, objtype=None):
#         if obj is None:
#             return self
#         if sys.version_info < (3,):
#             method_func = types.MethodType(self.safe_func, obj, objtype)
#         else:
#             method_func = types.MethodType(self.safe_func, obj)
#         return returns_excs(method_func)

#     def __call__(self, *args, **kwargs):
#         got = self.safe_func(*args, **kwargs)
#         if isinstance(got, Exception):
#             raise got
#         else:
#             return got


# # [CPYPARINSG] add maybe_make_safe
# def maybe_make_safe(maybe_safe_func):
#     if isinstance(maybe_safe_func, returns_excs):
#         maybe_make_safe.stats[HIT] += 1
#         return maybe_safe_func.safe_func
#     else:
#         maybe_make_safe.stats[MISS] += 1
#         return maybe_safe_func
# maybe_make_safe.stats = [0, 0]


class _ParseResultsWithOffset(object):
    # [CPYPARSING] add slots, getstate, setstate
    __slots__ = ['tup']
    def __init__(self, p1, p2):
        self.tup = (p1, p2)
    def __getitem__(self, i):
        return self.tup[i]
    def __repr__(self):
        return repr(self.tup[0])
    def setOffset(self, i):
        self.tup = (self.tup[0], i)
    # [CPYPARSING] add slots, getstate, setstate
    def __getstate__(self):
        return self.tup
    def __setstate__(self, state):
        self.tup = state

# [CPYPARSING] make it possible to pickle classes with C-level slots
try:
    from copyreg import __newobj__ as _copyreg_newobj, _slotnames as _copyreg_slotnames
except ImportError:
    from copy_reg import __newobj__ as _copyreg_newobj, _slotnames as _copyreg_slotnames

# [CPYPARSING] the C-level slots of the classes below aren't safe to use from multiple threads by themselves on
#  free-threaded Python, since one thread could be about to use what another one is replacing (and so freeing). So (all of
#  this does nothing with the GIL):
#  - what's in a slot (or a C-level global variable) that could be used by another thread is only replaced while holding
#    the lock (without doing anything else, other than setting other slots, so that they all change at once)
#  - it's only gotten either while holding the lock too or between start_reading and stop_reading (as while parsing, so
#    that parsing doesn't have to keep locking), in which case what replaces it has to call _keep_for_readers on it
#    afterwards, which keeps it from being freed until nothing is reading
#  - without holding the lock, putting what's in a slot in a variable (or returning it) has to go through _read, since
#    Cython gets it from the slot twice then (once to add a reference to it), and it could be replaced in between
cdef extern from *:
    """
    #ifdef Py_GIL_DISABLED
    typedef struct _cPyparsing_kept_t {
        PyObject *obj;
        struct _cPyparsing_kept_t *next;
    } _cPyparsing_kept_t;
    static PyMutex _cPyparsing_mutex = {0};
    static Py_ssize_t _cPyparsing_num_reading = 0;
    static _cPyparsing_kept_t *_cPyparsing_kept = NULL;
    static CYTHON_INLINE void _cPyparsing_lock(void) {
        PyMutex_Lock(&_cPyparsing_mutex);
        /* anything that sees what gets set while holding the lock also has to see everything that's in it */
        _Py_atomic_fence_release();
    }
    static CYTHON_INLINE void _cPyparsing_unlock(void) {
        PyMutex_Unlock(&_cPyparsing_mutex);
    }
    static void _cPyparsing_start_reading(void) {
        PyMutex_Lock(&_cPyparsing_mutex);
        _cPyparsing_num_reading++;
        PyMutex_Unlock(&_cPyparsing_mutex);
    }
    static void _cPyparsing_stop_reading(void) {
        _cPyparsing_kept_t *kept = NULL;
        PyMutex_Lock(&_cPyparsing_mutex);
        if (--_cPyparsing_num_reading == 0) {
            kept = _cPyparsing_kept;
            _cPyparsing_kept = NULL;
        }
        PyMutex_Unlock(&_cPyparsing_mutex);
        while (kept) {
            _cPyparsing_kept_t *next = kept->next;
            Py_DECREF(kept->obj);
            PyMem_RawFree(kept);
            kept = next;
        }
    }
    static void _cPyparsing_keep_for_readers(PyObject *obj) {
        _cPyparsing_kept_t *kept;
        if (obj == Py_None) return;
        Py_INCREF(obj);
        kept = (_cPyparsing_kept_t *) PyMem_RawMalloc(sizeof(_cPyparsing_kept_t));
        if (!kept) return;  /* (just never free it) */
        kept->obj = obj;
        PyMutex_Lock(&_cPyparsing_mutex);
        if (_cPyparsing_num_reading) {
            kept->next = _cPyparsing_kept;
            _cPyparsing_kept = kept;
            kept = NULL;
        }
        PyMutex_Unlock(&_cPyparsing_mutex);
        if (kept) {
            PyMem_RawFree(kept);
            Py_DECREF(obj);
        }
    }
    #define _cPyparsing_before_publishing() _Py_atomic_fence_release()
    #define _cPyparsing_after_check() _Py_atomic_fence_acquire()
    #define _cPyparsing_free_threaded 1
    #else
    #define _cPyparsing_lock() ((void)0)
    #define _cPyparsing_unlock() ((void)0)
    #define _cPyparsing_start_reading() ((void)0)
    #define _cPyparsing_stop_reading() ((void)0)
    #define _cPyparsing_keep_for_readers(obj) ((void)(obj))
    #define _cPyparsing_before_publishing() ((void)0)
    #define _cPyparsing_after_check() ((void)0)
    #define _cPyparsing_free_threaded 0
    #endif
    static CYTHON_INLINE PyObject *_cPyparsing_read(PyObject *obj) {
        Py_INCREF(obj);
        return obj;
    }
    """
    void _lock "_cPyparsing_lock"() noexcept
    void _unlock "_cPyparsing_unlock"() noexcept
    void _start_reading "_cPyparsing_start_reading"() noexcept
    void _stop_reading "_cPyparsing_stop_reading"() noexcept
    void _keep_for_readers "_cPyparsing_keep_for_readers"(object obj) noexcept
    object _read "_cPyparsing_read"(object obj)
    # for between setting some slots and setting the one that says that they've been set
    void _before_publishing "_cPyparsing_before_publishing"() noexcept
    # and for between checking the one that says that they've been set and using them
    void _after_check "_cPyparsing_after_check"() noexcept
    bint _free_threaded "_cPyparsing_free_threaded"

cdef inline object _get_from_dict(dict items, key):
    """Get items.get(key), when another thread could be removing it (which isn't safe with how Cython does it for a dict)."""
    if _free_threaded:
        return (<object>items).get(key)
    return items.get(key)

# [CPYPARSING] keep the attributes of ParseResults in C-level slots instead of in each instance's __dict__, since parsing
#  makes and reads huge numbers of ParseResults
@cython.auto_pickle(False)
cdef class _ParseResultsBase(object):
    """Base class of ParseResults that holds its attributes."""
    cdef public object _ParseResults__doinit
    cdef public object _ParseResults__asList
    cdef public object _ParseResults__modal
    cdef public object _ParseResults__toklist
    # what other ParseResults contain these can set these, and those can be used by different threads if they came from the
    #  packrat cache
    cdef object c_name  # _ParseResults__name
    cdef object c_parent  # _ParseResults__parent
    # these are almost always empty, so they're only made once something other than the C-level parser gets them (which
    #  different threads could do at the same time)
    cdef object c_tokdict  # _ParseResults__tokdict, or None if it hasn't been made
    cdef object c_accum_names  # _ParseResults__accumNames, or None if it hasn't been made

    @property
    def _ParseResults__name(self):
        _lock()
        name = self.c_name
        _unlock()
        return name

    @_ParseResults__name.setter
    def _ParseResults__name(self, name):
        _lock()
        old_name = self.c_name  # (so that it doesn't get freed while holding the lock)
        self.c_name = name
        _unlock()

    @property
    def _ParseResults__parent(self):
        _lock()
        parent = self.c_parent
        _unlock()
        return parent

    @_ParseResults__parent.setter
    def _ParseResults__parent(self, parent):
        _lock()
        old_parent = self.c_parent
        self.c_parent = parent
        _unlock()

    @property
    def _ParseResults__tokdict(self):
        if self.c_tokdict is None:
            tokdict = {}
            _lock()
            if self.c_tokdict is None:
                self.c_tokdict = tokdict
            _unlock()
        return self.c_tokdict

    @_ParseResults__tokdict.setter
    def _ParseResults__tokdict(self, tokdict):
        self.c_tokdict = tokdict

    @property
    def _ParseResults__accumNames(self):
        if self.c_accum_names is None:
            accum_names = {}
            _lock()
            if self.c_accum_names is None:
                self.c_accum_names = accum_names
            _unlock()
        return self.c_accum_names

    @_ParseResults__accumNames.setter
    def _ParseResults__accumNames(self, accum_names):
        self.c_accum_names = accum_names

class ParseResults(_ParseResultsBase):
    """Structured parse results, to provide multiple means of access to
    the parsed data:

       - as a list (``len(results)``)
       - by list index (``results[0], results[1]``, etc.)
       - by attribute (``results.<resultsName>`` - see :class:`ParserElement.setResultsName`)

    Example::

        integer = Word(nums)
        date_str = (integer.setResultsName("year") + '/'
                        + integer.setResultsName("month") + '/'
                        + integer.setResultsName("day"))
        # equivalent form:
        # date_str = integer("year") + '/' + integer("month") + '/' + integer("day")

        # parseString returns a ParseResults object
        result = date_str.parseString("1999/12/31")

        def test(s, fn=repr):
            print("%s -> %s" % (s, fn(eval(s))))
        test("list(result)")
        test("result[0]")
        test("result['month']")
        test("result.day")
        test("'month' in result")
        test("'minutes' in result")
        test("result.dump()", str)

    prints::

        list(result) -> ['1999', '/', '12', '/', '31']
        result[0] -> '1999'
        result['month'] -> '12'
        result.day -> '31'
        'month' in result -> True
        'minutes' in result -> False
        result.dump() -> ['1999', '/', '12', '/', '31']
        - day: 31
        - month: 12
        - year: 1999
    """
    def __new__(cls, toklist=None, name=None, asList=True, modal=True):
        if isinstance(toklist, cls):
            return toklist
        retobj = _ParseResultsBase.__new__(cls)
        retobj.__doinit = True
        return retobj

    # Performance tuning: we construct a *lot* of these, so keep this
    # constructor as small and fast as possible
    def __init__(self, toklist=None, name=None, asList=True, modal=True, isinstance=isinstance):
        if self.__doinit:
            self.__doinit = False
            self.__name = None
            self.__parent = None
            self.__accumNames = {}
            self.__asList = asList
            self.__modal = modal
            if toklist is None:
                toklist = []
            if isinstance(toklist, list):
                self.__toklist = toklist[:]
            elif isinstance(toklist, _generatorType):
                self.__toklist = list(toklist)
            else:
                self.__toklist = [toklist]
            self.__tokdict = dict()

        if name is not None and name:
            if not modal:
                self.__accumNames[name] = 0
            if isinstance(name, int):
                name = _ustr(name)  # will always return a str, but use _ustr for consistency
            self.__name = name
            if not (isinstance(toklist, (type(None), basestring, list)) and toklist in (None, '', [])):
                if isinstance(toklist, basestring):
                    toklist = [toklist]
                if asList:
                    if isinstance(toklist, ParseResults):
                        self[name] = _ParseResultsWithOffset(ParseResults(toklist.__toklist), 0)
                    else:
                        self[name] = _ParseResultsWithOffset(ParseResults(toklist[0]), 0)
                    self[name].__name = name
                else:
                    try:
                        self[name] = toklist[0]
                    except (KeyError, TypeError, IndexError):
                        self[name] = toklist

    def __getitem__(self, i):
        if isinstance(i, (int, slice)):
            return self.__toklist[i]
        else:
            if i not in self.__accumNames:
                return self.__tokdict[i][-1][0]
            else:
                return ParseResults([v[0] for v in self.__tokdict[i]])

    def __setitem__(self, k, v, isinstance=isinstance):
        if isinstance(v, _ParseResultsWithOffset):
            self.__tokdict[k] = self.__tokdict.get(k, list()) + [v]
            sub = v[0]
        elif isinstance(k, (int, slice)):
            self.__toklist[k] = v
            sub = v
        else:
            self.__tokdict[k] = self.__tokdict.get(k, list()) + [_ParseResultsWithOffset(v, 0)]
            sub = v
        if isinstance(sub, ParseResults):
            sub.__parent = wkref(self)

    def __delitem__(self, i):
        if isinstance(i, (int, slice)):
            mylen = len(self.__toklist)
            del self.__toklist[i]

            # convert int to slice
            if isinstance(i, int):
                if i < 0:
                    i += mylen
                i = slice(i, i + 1)
            # get removed indices
            removed = list(range(*i.indices(mylen)))
            removed.reverse()
            # fixup indices in token dictionary
            for name, occurrences in self.__tokdict.items():
                for j in removed:
                    for k, (value, position) in enumerate(occurrences):
                        occurrences[k] = _ParseResultsWithOffset(value, position - (position > j))
        else:
            del self.__tokdict[i]

    def __contains__(self, k):
        return k in self.__tokdict

    def __len__(self):
        return len(self.__toklist)

    def __bool__(self):
        return (not not self.__toklist)
    __nonzero__ = __bool__

    def __iter__(self):
        return iter(self.__toklist)

    def __reversed__(self):
        return iter(self.__toklist[::-1])

    def _iterkeys(self):
        if hasattr(self.__tokdict, "iterkeys"):
            return self.__tokdict.iterkeys()
        else:
            return iter(self.__tokdict)

    def _itervalues(self):
        return (self[k] for k in self._iterkeys())

    def _iteritems(self):
        return ((k, self[k]) for k in self._iterkeys())

    if PY_3:
        keys = _iterkeys
        """Returns an iterator of all named result keys."""

        values = _itervalues
        """Returns an iterator of all named result values."""

        items = _iteritems
        """Returns an iterator of all named result key-value tuples."""

    else:
        iterkeys = _iterkeys
        """Returns an iterator of all named result keys (Python 2.x only)."""

        itervalues = _itervalues
        """Returns an iterator of all named result values (Python 2.x only)."""

        iteritems = _iteritems
        """Returns an iterator of all named result key-value tuples (Python 2.x only)."""

        def keys(self):
            """Returns all named result keys (as a list in Python 2.x, as an iterator in Python 3.x)."""
            return list(self.iterkeys())

        def values(self):
            """Returns all named result values (as a list in Python 2.x, as an iterator in Python 3.x)."""
            return list(self.itervalues())

        def items(self):
            """Returns all named result key-values (as a list of tuples in Python 2.x, as an iterator in Python 3.x)."""
            return list(self.iteritems())

    def haskeys(self):
        """Since keys() returns an iterator, this method is helpful in bypassing
           code that looks for the existence of any defined results names."""
        return bool(self.__tokdict)

    def pop(self, *args, **kwargs):
        """
        Removes and returns item at specified index (default= ``last``).
        Supports both ``list`` and ``dict`` semantics for ``pop()``. If
        passed no argument or an integer argument, it will use ``list``
        semantics and pop tokens from the list of parsed tokens. If passed
        a non-integer argument (most likely a string), it will use ``dict``
        semantics and pop the corresponding value from any defined results
        names. A second default return value argument is supported, just as in
        ``dict.pop()``.

        Example::

            def remove_first(tokens):
                tokens.pop(0)
            print(OneOrMore(Word(nums)).parseString("0 123 321")) # -> ['0', '123', '321']
            print(OneOrMore(Word(nums)).addParseAction(remove_first).parseString("0 123 321")) # -> ['123', '321']

            label = Word(alphas)
            patt = label("LABEL") + OneOrMore(Word(nums))
            print(patt.parseString("AAB 123 321").dump())

            # Use pop() in a parse action to remove named result (note that corresponding value is not
            # removed from list form of results)
            def remove_LABEL(tokens):
                tokens.pop("LABEL")
                return tokens
            patt.addParseAction(remove_LABEL)
            print(patt.parseString("AAB 123 321").dump())

        prints::

            ['AAB', '123', '321']
            - LABEL: AAB

            ['AAB', '123', '321']
        """
        if not args:
            args = [-1]
        for k, v in kwargs.items():
            if k == 'default':
                args = (args[0], v)
            else:
                raise TypeError("pop() got an unexpected keyword argument '%s'" % k)
        if (isinstance(args[0], int)
                or len(args) == 1
                or args[0] in self):
            index = args[0]
            ret = self[index]
            del self[index]
            return ret
        else:
            defaultvalue = args[1]
            return defaultvalue

    def get(self, key, defaultValue=None):
        """
        Returns named result matching the given key, or if there is no
        such name, then returns the given ``defaultValue`` or ``None`` if no
        ``defaultValue`` is specified.

        Similar to ``dict.get()``.

        Example::

            integer = Word(nums)
            date_str = integer("year") + '/' + integer("month") + '/' + integer("day")

            result = date_str.parseString("1999/12/31")
            print(result.get("year")) # -> '1999'
            print(result.get("hour", "not specified")) # -> 'not specified'
            print(result.get("hour")) # -> None
        """
        if key in self:
            return self[key]
        else:
            return defaultValue

    def insert(self, index, insStr):
        """
        Inserts new element at location index in the list of parsed tokens.

        Similar to ``list.insert()``.

        Example::

            print(OneOrMore(Word(nums)).parseString("0 123 321")) # -> ['0', '123', '321']

            # use a parse action to insert the parse location in the front of the parsed results
            def insert_locn(locn, tokens):
                tokens.insert(0, locn)
            print(OneOrMore(Word(nums)).addParseAction(insert_locn).parseString("0 123 321")) # -> [0, '0', '123', '321']
        """
        self.__toklist.insert(index, insStr)
        # fixup indices in token dictionary
        for name, occurrences in self.__tokdict.items():
            for k, (value, position) in enumerate(occurrences):
                occurrences[k] = _ParseResultsWithOffset(value, position + (position > index))

    def append(self, item):
        """
        Add single element to end of ParseResults list of elements.

        Example::

            print(OneOrMore(Word(nums)).parseString("0 123 321")) # -> ['0', '123', '321']

            # use a parse action to compute the sum of the parsed integers, and add it to the end
            def append_sum(tokens):
                tokens.append(sum(map(int, tokens)))
            print(OneOrMore(Word(nums)).addParseAction(append_sum).parseString("0 123 321")) # -> ['0', '123', '321', 444]
        """
        self.__toklist.append(item)

    def extend(self, itemseq):
        """
        Add sequence of elements to end of ParseResults list of elements.

        Example::

            patt = OneOrMore(Word(alphas))

            # use a parse action to append the reverse of the matched strings, to make a palindrome
            def make_palindrome(tokens):
                tokens.extend(reversed([t[::-1] for t in tokens]))
                return ''.join(tokens)
            print(patt.addParseAction(make_palindrome).parseString("lskdj sdlkjf lksd")) # -> 'lskdjsdlkjflksddsklfjkldsjdksl'
        """
        if isinstance(itemseq, ParseResults):
            self.__iadd__(itemseq)
        else:
            self.__toklist.extend(itemseq)

    def clear(self):
        """
        Clear all elements and results names.
        """
        del self.__toklist[:]
        self.__tokdict.clear()

    def __getattr__(self, name):
        try:
            return self[name]
        except KeyError:
            # [CPYPARSING] use warn_on_undefined_ParseResults_name
            if __diag__.warn_on_undefined_ParseResults_name:
                warnings.warn("attempt to access undefined name on ParseResults object: " + repr(name), stacklevel=1)
            return ""

    def __add__(self, other):
        ret = self.copy()
        ret += other
        return ret

    def __iadd__(self, other):
        if other.__tokdict:
            offset = len(self.__toklist)
            addoffset = lambda a: offset if a < 0 else a + offset
            otheritems = other.__tokdict.items()
            otherdictitems = [(k, _ParseResultsWithOffset(v[0], addoffset(v[1])))
                              for k, vlist in otheritems for v in vlist]
            for k, v in otherdictitems:
                self[k] = v
                if isinstance(v[0], ParseResults):
                    v[0].__parent = wkref(self)

        self.__toklist += other.__toklist
        self.__accumNames.update(other.__accumNames)
        return self

    def __radd__(self, other):
        if isinstance(other, int) and other == 0:
            # useful for merging many ParseResults using sum() builtin
            return self.copy()
        else:
            # this may raise a TypeError - so be it
            return other + self

    def __repr__(self):
        return "(%s, %s)" % (repr(self.__toklist), repr(self.__tokdict))

    def __str__(self):
        return '[' + ', '.join(_ustr(i) if isinstance(i, ParseResults) else repr(i) for i in self.__toklist) + ']'

    def _asStringList(self, sep=''):
        out = []
        for item in self.__toklist:
            if out and sep:
                out.append(sep)
            if isinstance(item, ParseResults):
                out += item._asStringList()
            else:
                out.append(_ustr(item))
        return out

    def asList(self):
        """
        Returns the parse results as a nested list of matching tokens, all converted to strings.

        Example::

            patt = OneOrMore(Word(alphas))
            result = patt.parseString("sldkj lsdkj sldkj")
            # even though the result prints in string-like form, it is actually a pyparsing ParseResults
            print(type(result), result) # -> <class 'pyparsing.ParseResults'> ['sldkj', 'lsdkj', 'sldkj']

            # Use asList() to create an actual list
            result_list = result.asList()
            print(type(result_list), result_list) # -> <class 'list'> ['sldkj', 'lsdkj', 'sldkj']
        """
        return [res.asList() if isinstance(res, ParseResults) else res for res in self.__toklist]

    def asDict(self):
        """
        Returns the named parse results as a nested dictionary.

        Example::

            integer = Word(nums)
            date_str = integer("year") + '/' + integer("month") + '/' + integer("day")

            result = date_str.parseString('12/31/1999')
            print(type(result), repr(result)) # -> <class 'pyparsing.ParseResults'> (['12', '/', '31', '/', '1999'], {'day': [('1999', 4)], 'year': [('12', 0)], 'month': [('31', 2)]})

            result_dict = result.asDict()
            print(type(result_dict), repr(result_dict)) # -> <class 'dict'> {'day': '1999', 'year': '12', 'month': '31'}

            # even though a ParseResults supports dict-like access, sometime you just need to have a dict
            import json
            print(json.dumps(result)) # -> Exception: TypeError: ... is not JSON serializable
            print(json.dumps(result.asDict())) # -> {"month": "31", "day": "1999", "year": "12"}
        """
        if PY_3:
            item_fn = self.items
        else:
            item_fn = self.iteritems

        def toItem(obj):
            if isinstance(obj, ParseResults):
                if obj.haskeys():
                    return obj.asDict()
                else:
                    return [toItem(v) for v in obj]
            else:
                return obj

        return dict((k, toItem(v)) for k, v in item_fn())

    def copy(self):
        """
        Returns a new copy of a :class:`ParseResults` object.
        """
        # [CPYPARSING] fast copy: bypass __new__/__init__ to avoid redundant
        # isinstance checks, temporary dict allocations, and extra assignments
        return _copy_ParseResults(self)


    def asXML(self, doctag=None, namedItemsOnly=False, indent="", formatted=True):
        """
        (Deprecated) Returns the parse results as XML. Tags are created for tokens and lists that have defined results names.
        """
        nl = "\n"
        out = []
        namedItems = dict((v[1], k) for (k, vlist) in self.__tokdict.items()
                          for v in vlist)
        nextLevelIndent = indent + "  "

        # collapse out indents if formatting is not desired
        if not formatted:
            indent = ""
            nextLevelIndent = ""
            nl = ""

        selfTag = None
        if doctag is not None:
            selfTag = doctag
        else:
            if self.__name:
                selfTag = self.__name

        if not selfTag:
            if namedItemsOnly:
                return ""
            else:
                selfTag = "ITEM"

        out += [nl, indent, "<", selfTag, ">"]

        for i, res in enumerate(self.__toklist):
            if isinstance(res, ParseResults):
                if i in namedItems:
                    out += [res.asXML(namedItems[i],
                                      namedItemsOnly and doctag is None,
                                      nextLevelIndent,
                                      formatted)]
                else:
                    out += [res.asXML(None,
                                      namedItemsOnly and doctag is None,
                                      nextLevelIndent,
                                      formatted)]
            else:
                # individual token, see if there is a name for it
                resTag = None
                if i in namedItems:
                    resTag = namedItems[i]
                if not resTag:
                    if namedItemsOnly:
                        continue
                    else:
                        resTag = "ITEM"
                xmlBodyText = _xml_escape(_ustr(res))
                out += [nl, nextLevelIndent, "<", resTag, ">",
                        xmlBodyText,
                                                "</", resTag, ">"]

        out += [nl, indent, "</", selfTag, ">"]
        return "".join(out)

    def __lookup(self, sub):
        for k, vlist in self.__tokdict.items():
            for v, loc in vlist:
                if sub is v:
                    return k
        return None

    def getName(self):
        r"""
        Returns the results name for this token expression. Useful when several
        different expressions might match at a particular location.

        Example::

            integer = Word(nums)
            ssn_expr = Regex(r"\d\d\d-\d\d-\d\d\d\d")
            house_number_expr = Suppress('#') + Word(nums, alphanums)
            user_data = (Group(house_number_expr)("house_number")
                        | Group(ssn_expr)("ssn")
                        | Group(integer)("age"))
            user_info = OneOrMore(user_data)

            result = user_info.parseString("22 111-22-3333 #221B")
            for item in result:
                print(item.getName(), ':', item[0])

        prints::

            age : 22
            ssn : 111-22-3333
            house_number : 221B
        """
        if self.__name:
            return self.__name
        elif self.__parent:
            par = self.__parent()
            if par:
                return par.__lookup(self)
            else:
                return None
        elif (len(self) == 1
              and len(self.__tokdict) == 1
              and next(iter(self.__tokdict.values()))[0][1] in (0, -1)):
            return next(iter(self.__tokdict.keys()))
        else:
            return None

    def dump(self, indent='', full=True, include_list=True, _depth=0):
        """
        Diagnostic method for listing out the contents of
        a :class:`ParseResults`. Accepts an optional ``indent`` argument so
        that this string can be embedded in a nested display of other data.

        Example::

            integer = Word(nums)
            date_str = integer("year") + '/' + integer("month") + '/' + integer("day")

            result = date_str.parseString('12/31/1999')
            print(result.dump())

        prints::

            ['12', '/', '31', '/', '1999']
            - day: 1999
            - month: 31
            - year: 12
        """
        out = []
        NL = '\n'
        if include_list:
            out.append(indent + _ustr(self.asList()))
        else:
            out.append('')

        if full:
            if self.haskeys():
                items = sorted((str(k), v) for k, v in self.items())
                for k, v in items:
                    if out:
                        out.append(NL)
                    out.append("%s%s- %s: " % (indent, ('  ' * _depth), k))
                    if isinstance(v, ParseResults):
                        if v:
                            out.append(v.dump(indent=indent, full=full, include_list=include_list, _depth=_depth + 1))
                        else:
                            out.append(_ustr(v))
                    else:
                        out.append(repr(v))
            elif any(isinstance(vv, ParseResults) for vv in self):
                v = self
                for i, vv in enumerate(v):
                    if isinstance(vv, ParseResults):
                        out.append("\n%s%s[%d]:\n%s%s%s" % (indent,
                                                            ('  ' * (_depth)),
                                                            i,
                                                            indent,
                                                            ('  ' * (_depth + 1)),
                                                            vv.dump(indent=indent,
                                                                    full=full,
                                                                    include_list=include_list,
                                                                    _depth=_depth + 1)))
                    else:
                        out.append("\n%s%s[%d]:\n%s%s%s" % (indent,
                                                            ('  ' * (_depth)),
                                                            i,
                                                            indent,
                                                            ('  ' * (_depth + 1)),
                                                            _ustr(vv)))

        return "".join(out)

    def pprint(self, *args, **kwargs):
        """
        Pretty-printer for parsed results as a list, using the
        `pprint <https://docs.python.org/3/library/pprint.html>`_ module.
        Accepts additional positional or keyword args as defined for
        `pprint.pprint <https://docs.python.org/3/library/pprint.html#pprint.pprint>`_ .

        Example::

            ident = Word(alphas, alphanums)
            num = Word(nums)
            func = Forward()
            term = ident | num | Group('(' + func + ')')
            func <<= ident + Group(Optional(delimitedList(term)))
            result = func.parseString("fna a,b,(fnb c,d,200),100")
            result.pprint(width=40)

        prints::

            ['fna',
             ['a',
              'b',
              ['(', 'fnb', ['c', 'd', '200'], ')'],
              '100']]
        """
        pprint.pprint(self.asList(), *args, **kwargs)

    # add support for pickle protocol
    # [CPYPARSING] use what object.__reduce_ex__ does for protocol 2 and later for every protocol, since it doesn't
    #  support older protocols for classes with C-level slots
    def __reduce__(self):
        return (_copyreg_newobj, (type(self),) + tuple(self.__getnewargs__()), self.__getstate__())

    def __getstate__(self):
        return (self.__toklist,
                (self.__tokdict.copy(),
                 self.__parent is not None and self.__parent() or None,
                 self.__accumNames,
                 self.__name))

    def __setstate__(self, state):
        self.__toklist = state[0]
        self.__tokdict, par, inAccumNames, self.__name = state[1]
        self.__accumNames = {}
        self.__accumNames.update(inAccumNames)
        if par is not None:
            self.__parent = wkref(par)
        else:
            self.__parent = None

    def __getnewargs__(self):
        return self.__toklist, self.__name, self.__asList, self.__modal

    def __dir__(self):
        return dir(type(self)) + list(self.keys())

    @classmethod
    def from_dict(cls, other, name=None):
        """
        Helper classmethod to construct a ParseResults from a dict, preserving the
        name-value relations as results names. If an optional 'name' argument is
        given, a nested ParseResults will be returned
        """
        def is_iterable(obj):
            try:
                iter(obj)
            except Exception:
                return False
            else:
                if PY_3:
                    return not isinstance(obj, (str, bytes))
                else:
                    return not isinstance(obj, basestring)

        ret = cls([])
        for k, v in other.items():
            if isinstance(v, Mapping):
                ret += cls.from_dict(v, name=k)
            else:
                ret += cls([v], name=k, asList=is_iterable(v))
        if name is not None:
            ret = cls([ret], name=name)
        return ret

MutableMapping.register(ParseResults)

# [CPYPARSING] fast ParseResults helpers
_ParseResults_cls = ParseResults

cdef _ParseResultsBase _new_ParseResults(toklist, asList, modal):
    """Equivalent to ParseResults(toklist, None, asList=asList, modal=modal) for a list, but without copying it."""
    cdef _ParseResultsBase retobj = <_ParseResultsBase>_cPyparsing_tp_new_of(_ParseResultsBase, _ParseResults_cls, _empty_tuple)
    retobj._ParseResults__doinit = False
    retobj._ParseResults__asList = asList
    retobj._ParseResults__modal = modal
    retobj._ParseResults__toklist = toklist
    return retobj

cdef _ParseResultsBase _copy_ParseResults(_ParseResultsBase toks):
    """Equivalent to toks.copy()."""
    cdef _ParseResultsBase ret = _new_ParseResults(toks._ParseResults__toklist[:], toks._ParseResults__asList, toks._ParseResults__modal)
    if toks.c_tokdict:
        ret.c_tokdict = toks.c_tokdict.copy()
    if toks.c_accum_names:
        ret.c_accum_names = toks.c_accum_names.copy()
    _lock()
    ret.c_parent = toks.c_parent
    ret.c_name = toks.c_name
    _unlock()
    return ret

cdef inline bint _has_tokens(toks) except -1:
    """Equivalent to bool(toks or toks.haskeys())."""
    if type(toks) is _ParseResults_cls:
        return bool((<_ParseResultsBase>toks)._ParseResults__toklist) or bool((<_ParseResultsBase>toks).c_tokdict)
    return bool(toks or toks.haskeys())

cdef inline object _iadd_tokens(toks, other):
    """Equivalent to toks += other; returns the new toks."""
    if (
        type(toks) is _ParseResults_cls
        and type(other) is _ParseResults_cls
        and not (<_ParseResultsBase>other).c_tokdict
    ):
        # same as ParseResults.__iadd__ when other has no named results
        (<_ParseResultsBase>toks)._ParseResults__toklist += (<_ParseResultsBase>other)._ParseResults__toklist
        if (<_ParseResultsBase>other).c_accum_names:
            toks._ParseResults__accumNames.update((<_ParseResultsBase>other).c_accum_names)
        return toks
    toks += other
    return toks

def col (loc, strg):
    """Returns current column within a string, counting newlines as line separators.
   The first column is number 1.

   Note: the default parsing behavior is to expand tabs in the input string
   before starting the parsing process.  See
   :class:`ParserElement.parseString` for more
   information on parsing strings containing ``<TAB>`` s, and suggested
   methods to maintain a consistent view of the parsed string, the parse
   location, and line and column positions within the parsed string.
   """
    s = strg
    return 1 if 0 < loc < len(s) and s[loc-1] == '\n' else loc - s.rfind("\n", 0, loc)

def lineno(loc, strg):
    """Returns current line number within a string, counting newlines as line separators.
    The first line is number 1.

    Note - the default parsing behavior is to expand tabs in the input string
    before starting the parsing process.  See :class:`ParserElement.parseString`
    for more information on parsing strings containing ``<TAB>`` s, and
    suggested methods to maintain a consistent view of the parsed string, the
    parse location, and line and column positions within the parsed string.
    """
    return strg.count("\n", 0, loc) + 1

def line(loc, strg):
    """Returns the line of text containing loc within a string, counting newlines as line separators.
       """
    lastCR = strg.rfind("\n", 0, loc)
    nextCR = strg.find("\n", loc)
    if nextCR >= 0:
        return strg[lastCR + 1:nextCR]
    else:
        return strg[lastCR + 1:]

def _defaultStartDebugAction(instring, loc, expr):
    print(("Match " + _ustr(expr) + " at loc " + _ustr(loc) + "(%d,%d)" % (lineno(loc, instring), col(loc, instring))))

def _defaultSuccessDebugAction(instring, startloc, endloc, expr, toks):
    # [CPYPARSING] use custom list_str
    print("Matched " + _ustr(expr) + " -> " + list_str(toks.asList()))

def _defaultExceptionDebugAction(instring, loc, expr, exc):
    print("Exception raised:" + _ustr(exc))

def nullDebugAction(*args):
    """'Do-nothing' debug action, to suppress debugging output during parsing."""
    pass

# Only works on Python 3.x - nonlocal is toxic to Python 2 installs
#~ 'decorator to trim function calls to match the arity of the target'
#~ def _trim_arity(func, maxargs=3):
    #~ if func in singleArgBuiltins:
        #~ return lambda s,l,t: func(t)
    #~ limit = 0
    #~ foundArity = False
    #~ def wrapper(*args):
        #~ nonlocal limit,foundArity
        #~ while 1:
            #~ try:
                #~ ret = func(*args[limit:])
                #~ foundArity = True
                #~ return ret
            #~ except TypeError:
                #~ if limit == maxargs or foundArity:
                    #~ raise
                #~ limit += 1
                #~ continue
    #~ return wrapper

# this version is Python 2.x-3.x cross-compatible
'decorator to trim function calls to match the arity of the target'
def _trim_arity(func, maxargs=2):
    if func in singleArgBuiltins:
        return lambda s, l, t: func(t)
    limit = [0]
    foundArity = [False]

    # [CPYPARSING] use _trim_arity.inspect_tracebacks
    if _trim_arity.inspect_tracebacks:
        # traceback return data structure changed in Py3.5 - normalize back to plain tuples
        if system_version[:2] >= (3, 5):
            def extract_stack(limit=0):
                # special handling for Python 3.5.0 - extra deep call stack by 1
                offset = -3 if system_version == (3, 5, 0) else -2
                frame_summary = traceback.extract_stack(limit=-offset + limit - 1)[offset]
                return [frame_summary[:2]]
            def extract_tb(tb, limit=0):
                frames = traceback.extract_tb(tb, limit=limit)
                frame_summary = frames[-1]
                return [frame_summary[:2]]
        else:
            extract_stack = traceback.extract_stack
            extract_tb = traceback.extract_tb

    # synthesize what would be returned by traceback.extract_stack at the call to
    # user's parse action 'func', so that we don't incur call penalty at parse time

    # [CPYPARSING] use preprocessed constants
    pa_call_line_synth = (_FILE_NAME, _WRAP_CALL_LINE_NUM)

    def wrapper(*args):
        while 1:
            try:
                ret = func(*args[limit[0]:])
                foundArity[0] = True
                return ret
            except TypeError:
                # re-raise TypeErrors if they did not come from our arity testing
                if foundArity[0]:
                    raise
                else:
                    # [CPYPARSING] use _trim_arity.inspect_tracebacks
                    if _trim_arity.inspect_tracebacks:
                        try:
                            tb = sys.exc_info()[-1]
                            if not extract_tb(tb, limit=2)[-1][:2] == pa_call_line_synth:
                                raise
                        finally:
                            try:
                                del tb
                            except NameError:
                                pass

                if limit[0] <= maxargs:
                    limit[0] += 1
                    continue
                raise

    # [CPYPARSING] use update_wrapper
    if sys.version_info >= (3,):
        wrapper = update_wrapper(wrapper, func)

    # copy func name to wrapper for sensible debug output
    func_name = "<parse action>"
    try:
        func_name = getattr(func, '__name__',
                            getattr(func, '__class__').__name__)
    except Exception:
        func_name = str(func)

    # [CPYPARSING] apply py_str
    wrapper.__name__ = py_str(func_name)

    return wrapper

# [CPYPARSING] add _trim_arity.inspect_tracebacks
_trim_arity.inspect_tracebacks = False


# [CPYPARSING] HIT, MISS are constants
HIT, MISS = 0, 1
# [CPYPARSING] TRY, MATCH, FAIL are constants
TRY, MATCH, FAIL = 0, 1, 2


# [CPYPARSING] caches are normal global classes
class _UnboundedCache(object):
    def __init__(self):
        self.not_in_cache = object()
        # [CPYPARSING] add self.cache
        self.cache = {}

    def get(self, key):
        return self.cache.get(key, self.not_in_cache)

    def set(self, key, value):
        self.cache[key] = value

    # [CPYPARSING] add update
    def update(self, update_dict):
        self.cache.update(update_dict)

    def clear(self):
        self.cache.clear()

    def __len__(self):
        return len(self.cache)

    # [CPYPARSING] add __reduce__
    def __reduce__(self):
        return (self.__class__, (), {"cache": self.cache})

if _OrderedDict is not None:
    class _FifoCache(object):
        def __init__(self, size):
            self.not_in_cache = object()
            # [CPYPARSING] add self.size, self.cache
            self.size = size
            self.cache = _OrderedDict()

        def get(self, key):
            return self.cache.get(key, self.not_in_cache)

        def set(self, key, value):
            self.cache[key] = value
            while len(self.cache) > self.size:
                try:
                    self.cache.popitem(False)
                except KeyError:
                    pass

        # [CPYPARSING] add update
        def update(self, update_dict):
            self.cache.update(update_dict)
            while len(self.cache) > self.size:
                try:
                    self.cache.popitem(False)
                except KeyError:
                    pass

        def clear(self):
            self.cache.clear()

        def __len__(self):
            return len(self.cache)

        # [CPYPARSING] add __reduce__
        def __reduce__(self):
            return (self.__class__, (self.size,), {"cache": self.cache})

    # [CPYPARSING] Python 2's OrderedDict is written in Python, so two threads can't change it at the same time
    if not PY_3:
        _UnlockedFifoCache = _FifoCache

        class _FifoCache(_UnlockedFifoCache):
            lock = RLock()

            def set(self, key, value):
                with self.lock:
                    _UnlockedFifoCache.set(self, key, value)

            def update(self, update_dict):
                with self.lock:
                    _UnlockedFifoCache.update(self, update_dict)

            def clear(self):
                with self.lock:
                    _UnlockedFifoCache.clear(self)

else:
    class _FifoCache(object):
        def __init__(self, size):
            self.not_in_cache = object()
            # [CPYPARSING] add self.size, self.cache
            self.size = size
            self.cache = {}
            self.key_fifo = collections.deque([], self.size)

        def get(self, key):
            return self.cache.get(key, self.not_in_cache)

        def set(self, key, value):
            self.cache[key] = value
            while len(self.key_fifo) > self.size:
                self.cache.pop(self.key_fifo.popleft(), None)
            self.key_fifo.append(key)

        def clear(self):
            self.cache.clear()
            self.key_fifo.clear()

        def __len__(self):
            return len(self.cache)

        # [CPYPARSING] add __reduce__
        def __reduce__(self):
            return (self.__class__, (self.size,), {"cache": self.cache, "key_fifo": self.key_fifo})


# [CPYPARSING] whitespace skipping helper
cdef object _skip_whitespace(instring, Py_ssize_t loc, wt):
    """Equivalent to the whitespace skipping loop in ParserElement.preParse."""
    cdef Py_ssize_t instrlen = len(instring)
    while loc < instrlen and instring[loc] in wt:
        loc += 1
    return loc

# [CPYPARSING] packrat cache helpers
_UnboundedCache_cls = _UnboundedCache
_UnboundedCache_set = _UnboundedCache.set

cdef inline _cache_set(cache, key, value):
    """Equivalent to cache.set(key, value)."""
    if type(cache) is _UnboundedCache_cls and _UnboundedCache_cls.set is _UnboundedCache_set:
        cache.cache[key] = value
    else:
        cache.set(key, value)

# [CPYPARSING] for _get_ready_to_parse: a number that's incremented whenever anything that it looks at might have changed,
#  and a dict mapping type to what _get_type_impls returned for it
cdef Py_ssize_t _ready_epoch = 1
cdef dict _type_impls = {}
# the most classes to remember anything about, since a program that keeps making new ones shouldn't leak them
cdef Py_ssize_t _MAX_CLASSES = 1000

cdef enum:
    # what parsing an element does at a character that isn't in its first chars (see _load_first_chars)
    _FIRST_UNKNOWN = 0
    _FIRST_FAILS = 1
    _FIRST_EMPTY = 2

cdef _start_new_epoch():
    """Make every element get ready to parse again before it's next parsed."""
    global _ready_epoch
    _lock()
    _ready_epoch += 1
    _unlock()

cdef enum:
    # whether anything relies on what's in one of the classes below
    _WATCH_NOTHING = 0
    _WATCH_RELIED_ON = 1
    _WATCH_UNRELIABLE = 2  # nothing does anymore, since it changed after something did

cdef int _note_change(int* watch_state) except -1:
    """Start a new epoch if anything relied on what just changed."""
    if watch_state[0] == _WATCH_RELIED_ON:
        watch_state[0] = _WATCH_UNRELIABLE
        _start_new_epoch()
    return 0

# [CPYPARSING] what the C-level parser finds out about an element can depend on what's in the list or set in one of its
#  attributes, so ParserElement puts these in them, which notice when they're changed
@cython.final
@cython.auto_pickle(False)
cdef class _WatchedList(list):
    """A list that _can_rely_on works on."""
    cdef int watch_state

    # (so that x.exprs = y.exprs[:] works as well as x.exprs = y.exprs)
    def __getitem__(self, index):
        items = list.__getitem__(self, index)
        return _WatchedList(items) if isinstance(index, slice) else items

    # (what's in it could contain it)
    def __reduce__(self):
        return (_WatchedList, (), None, iter(self))

    def __setitem__(self, index, item):
        list.__setitem__(self, index, item)
        _note_change(&self.watch_state)

    def __delitem__(self, index):
        list.__delitem__(self, index)
        _note_change(&self.watch_state)

    def __iadd__(self, items):
        self.extend(items)
        return self

    def __imul__(self, times):
        list.__imul__(self, times)
        _note_change(&self.watch_state)
        return self

    def append(self, item):
        list.append(self, item)
        _note_change(&self.watch_state)

    def extend(self, items):
        try:
            list.extend(self, items)
        finally:
            _note_change(&self.watch_state)

    def insert(self, index, item):
        list.insert(self, index, item)
        _note_change(&self.watch_state)

    def remove(self, item):
        list.remove(self, item)
        _note_change(&self.watch_state)

    def pop(self, *args):
        item = list.pop(self, *args)
        _note_change(&self.watch_state)
        return item

    def clear(self):
        del self[:]

    def sort(self, *args, **kwargs):
        try:
            list.sort(self, *args, **kwargs)
        finally:
            _note_change(&self.watch_state)

    def reverse(self):
        list.reverse(self)
        _note_change(&self.watch_state)

@cython.final
@cython.auto_pickle(False)
cdef class _WatchedSet(set):
    """A set that _can_rely_on works on."""
    cdef int watch_state

    def __reduce__(self):
        return (_WatchedSet, (list(self),))

    def __repr__(self):
        return repr(set(self))

    def __ior__(self, items):
        set.__ior__(self, items)
        _note_change(&self.watch_state)
        return self

    def __iand__(self, items):
        set.__iand__(self, items)
        _note_change(&self.watch_state)
        return self

    def __isub__(self, items):
        set.__isub__(self, items)
        _note_change(&self.watch_state)
        return self

    def __ixor__(self, items):
        set.__ixor__(self, items)
        _note_change(&self.watch_state)
        return self

    def add(self, item):
        set.add(self, item)
        _note_change(&self.watch_state)

    def update(self, *args):
        try:
            set.update(self, *args)
        finally:
            _note_change(&self.watch_state)

    def remove(self, item):
        set.remove(self, item)
        _note_change(&self.watch_state)

    def discard(self, item):
        set.discard(self, item)
        _note_change(&self.watch_state)

    def pop(self):
        item = set.pop(self)
        _note_change(&self.watch_state)
        return item

    def clear(self):
        set.clear(self)
        _note_change(&self.watch_state)

    def difference_update(self, *args):
        try:
            set.difference_update(self, *args)
        finally:
            _note_change(&self.watch_state)

    def intersection_update(self, *args):
        set.intersection_update(self, *args)
        _note_change(&self.watch_state)

    def symmetric_difference_update(self, items):
        set.symmetric_difference_update(self, items)
        _note_change(&self.watch_state)

cdef bint _can_rely_on(items):
    """Whether a new epoch will start if items changes (which has to be checked before looking at what's in it)."""
    cdef int* watch_state
    if type(items) is _WatchedList:
        watch_state = &(<_WatchedList>items).watch_state
    elif type(items) is _WatchedSet:
        watch_state = &(<_WatchedSet>items).watch_state
    else:
        return type(items) is str or type(items) is frozenset
    if watch_state[0] == _WATCH_UNRELIABLE:
        return False
    watch_state[0] = _WATCH_RELIED_ON
    return True

cdef inline list _get_list(items):
    """Get items as a list, without copying it if it already is one (this is faster to go through than a _WatchedList that
    Cython doesn't know is a list, which it doesn't have to treat like one)."""
    if type(items) is _WatchedList or type(items) is list:
        return <list>items
    return list(items)

cdef extern from *:
    """
    static int _cPyparsing_generic_setattr(PyObject *obj, PyObject *name, PyObject *value) {
        return PyObject_GenericSetAttr(obj, name, value);
    }
    static int _cPyparsing_generic_delattr(PyObject *obj, PyObject *name) {
        return PyObject_GenericSetAttr(obj, name, NULL);
    }
    """
    int _cPyparsing_generic_setattr(object obj, object name, object value) except -1
    int _cPyparsing_generic_delattr(object obj, object name) except -1

# [CPYPARSING] keep the attributes of ParserElement that parsing uses in C-level slots instead of in each instance's
#  __dict__, since looking them up in Python is a large part of the time that parsing takes
@cython.auto_pickle(False)
cdef class _ParserElementBase(object):
    """Base class of ParserElement that holds the attributes that parsing uses."""
    # (all of these are set by ParserElement.__init__, and have to be in _element_slots)
    cdef object c_parseAction
    cdef object c_failAction
    cdef object c_resultsName
    cdef public object saveAsList  # (these are public since they're bools, which are never freed)
    cdef public object modalResults
    cdef object c_skipWhitespace
    cdef object c_whiteChars
    cdef object c_ignoreExprs
    cdef object c_debug
    cdef public object mayIndexError
    cdef object c_errmsg
    cdef object c_callPreparse
    cdef public object callDuringTry
    # expr and exprs, or None for elements that don't have them
    cdef object c_expr
    cdef object c_exprs

    # what the C-level parser knows about this element (see _get_ready_to_parse); none of these are copied
    cdef Py_ssize_t ready_epoch  # what _ready_epoch was when these were set (0 if they haven't been)
    cdef int impl  # which C-level implementation of parseImpl to use
    cdef int post_impl  # which C-level implementation of postParse to use
    cdef bint pre_impl  # whether to use the C-level implementation of preParse
    cdef bint try_impl  # and of tryParse and canParseNext
    cdef bint parse_impl  # and of _parse
    cdef object c_match  # match, for Literals and Keywords
    cdef Py_UCS4 first_char
    cdef object re_match_method  # re_match, for Regexes and _WordRegexes, or None if _load_regex hasn't gotten it yet
    cdef bint has_groupdict  # whether the regex of a Regex has any named groups
    cdef bint is_multiline  # whether the regex of a Regex was given the re.MULTILINE flag
    cdef bint using_expr_order  # whether an adaptive MatchFirst is being parsed
    # the characters in white_chars, if they're all ASCII (see _load_white_chars)
    cdef object white_chars
    cdef unsigned long long low_white_chars
    cdef unsigned long long high_white_chars
    # what characters this can start with (see _load_first_chars)
    cdef Py_ssize_t first_epoch  # what _ready_epoch was when these were set (0 if they haven't been)
    cdef int first_state  # one of _FIRST_*
    cdef unsigned long long low_first_chars
    cdef unsigned long long high_first_chars
    cdef object first_elem
    cdef bint first_can_change  # whether they've changed before

    # notice when what the C-level parser found out from an attribute in __dict__ might have changed
    def __setattr__(self, name, value):
        _cPyparsing_generic_setattr(self, name, value)
        if name == "pureActions":
            # (see _is_pure)
            _cPyparsing_generic_setattr(self, "_pure_actions", tuple(self.parseAction) if value else None)
        if self.ready_epoch != 0 and name in _ready_attrs:
            self.ready_epoch = 0
            _changed(self)

    def __delattr__(self, name):
        _cPyparsing_generic_delattr(self, name)
        if self.ready_epoch != 0 and name in _ready_attrs:
            self.ready_epoch = 0
            _changed(self)

    @property
    def resultsName(self):
        _lock()
        value = self.c_resultsName
        _unlock()
        return value

    @resultsName.setter
    def resultsName(self, value):
        _lock()
        old_value = self.c_resultsName
        self.c_resultsName = value
        _unlock()
        _keep_for_readers(old_value)

    @property
    def errmsg(self):
        _lock()
        value = self.c_errmsg
        _unlock()
        return value

    @errmsg.setter
    def errmsg(self, value):
        _lock()
        old_value = self.c_errmsg
        self.c_errmsg = value
        _unlock()
        _keep_for_readers(old_value)

    # changing any of the ones from here on could change what _load_first_chars finds
    @property
    def parseAction(self):
        _lock()
        value = self.c_parseAction
        _unlock()
        return value

    @parseAction.setter
    def parseAction(self, value):
        _lock()
        old_value = self.c_parseAction
        self.c_parseAction = value
        _unlock()
        _keep_for_readers(old_value)
        _changed(self)

    @property
    def failAction(self):
        _lock()
        value = self.c_failAction
        _unlock()
        return value

    @failAction.setter
    def failAction(self, value):
        _lock()
        old_value = self.c_failAction
        self.c_failAction = value
        _unlock()
        _keep_for_readers(old_value)
        _changed(self)

    @property
    def skipWhitespace(self):
        _lock()
        value = self.c_skipWhitespace
        _unlock()
        return value

    @skipWhitespace.setter
    def skipWhitespace(self, value):
        _lock()
        old_value = self.c_skipWhitespace
        self.c_skipWhitespace = value
        _unlock()
        _keep_for_readers(old_value)
        _changed(self)

    @property
    def whiteChars(self):
        _lock()
        value = self.c_whiteChars
        _unlock()
        return value

    @whiteChars.setter
    def whiteChars(self, value):
        _lock()
        old_value = self.c_whiteChars
        self.c_whiteChars = value
        _unlock()
        _keep_for_readers(old_value)
        _changed(self)

    @property
    def ignoreExprs(self):
        _lock()
        value = self.c_ignoreExprs
        _unlock()
        return value

    @ignoreExprs.setter
    def ignoreExprs(self, value):
        _lock()
        old_value = self.c_ignoreExprs
        self.c_ignoreExprs = value
        _unlock()
        _keep_for_readers(old_value)
        _changed(self)

    @property
    def debug(self):
        _lock()
        value = self.c_debug
        _unlock()
        return value

    @debug.setter
    def debug(self, value):
        _lock()
        old_value = self.c_debug
        self.c_debug = value
        _unlock()
        _keep_for_readers(old_value)
        _changed(self)

    @property
    def callPreparse(self):
        _lock()
        value = self.c_callPreparse
        _unlock()
        return value

    @callPreparse.setter
    def callPreparse(self, value):
        _lock()
        old_value = self.c_callPreparse
        self.c_callPreparse = value
        _unlock()
        _keep_for_readers(old_value)
        _changed(self)

    # expr and exprs should only exist once they've been set
    @property
    def expr(self):
        _lock()
        expr = self.c_expr
        _unlock()
        if expr is None and not isinstance(self, _ParseElementEnhance_cls):
            raise AttributeError("'" + type(self).__name__ + "' object has no attribute 'expr'")
        return expr

    @expr.setter
    def expr(self, expr):
        _lock()
        old_expr = self.c_expr
        self.c_expr = expr
        _unlock()
        _keep_for_readers(old_expr)
        _changed(self)

    @property
    def exprs(self):
        _lock()
        exprs = self.c_exprs
        _unlock()
        if exprs is None:
            raise AttributeError("'" + type(self).__name__ + "' object has no attribute 'exprs'")
        return exprs

    @exprs.setter
    def exprs(self, exprs):
        _lock()
        old_exprs = self.c_exprs
        self.c_exprs = exprs
        _unlock()
        _keep_for_readers(old_exprs)
        _changed(self)

cdef object _get_errmsg(_ParserElementBase el):
    """Get el.errmsg, even if el's class overrides it (likewise for the ones below)."""
    errmsg = _read(el.c_errmsg)
    return errmsg if errmsg is not None else (<object>el).errmsg

cdef list _get_ignore_exprs(_ParserElementBase el):
    """Get el.ignoreExprs."""
    ignore_exprs = _read(el.c_ignoreExprs)
    return _get_list(ignore_exprs if ignore_exprs is not None else (<object>el).ignoreExprs or ())

cdef list _get_exprs(_ParserElementBase el):
    """Get el.exprs."""
    exprs = _read(el.c_exprs)
    return _get_list(exprs if exprs is not None else (<object>el).exprs)

cdef object _get_expr(_ParserElementBase el):
    """Get el.expr."""
    expr = _read(el.c_expr)
    return expr if expr is not None else (<object>el).expr

cdef inline _changed(_ParserElementBase elem):
    """Note that something that _load_first_chars looks at changed."""
    # (if it couldn't tell for elem, then it can't have for anything that would depend on elem)
    if elem.first_epoch == _ready_epoch and elem.first_state != _FIRST_UNKNOWN:
        elem.first_can_change = True
        _start_new_epoch()

# the names of the attributes in _ParserElementBase
_element_slots = (
    "parseAction",
    "failAction",
    "resultsName",
    "saveAsList",
    "modalResults",
    "skipWhitespace",
    "whiteChars",
    "ignoreExprs",
    "debug",
    "mayIndexError",
    "errmsg",
    "callPreparse",
    "callDuringTry",
    "expr",
    "exprs",
)
# the names of the attributes that aren't in _ParserElementBase that _get_ready_to_parse or _load_first_chars look at
cdef frozenset _ready_attrs = frozenset((
    "__class__",
    "_parse",
    "_skipIgnorables",
    "adaptive_mode",
    "adaptive_usage",
    "canParseNext",
    "caseless",
    "failsLikeExpr",
    "firstMatchChar",
    "flags",
    "match",
    "matchLen",
    "not_ender",
    "parseImpl",
    "postParse",
    "preParse",
    "pureActions",
    "re",
    "re_match",
    "reString",
    "resultsName",
    "tryParse",
))

cdef dict _get_element_attrs(elem):
    """Get all the instance attributes of the given ParserElement, including the ones in _ParserElementBase."""
    cdef dict attrs = elem.__dict__.copy()
    for name in _element_slots:
        try:
            attrs[name] = getattr(elem, name)
        except AttributeError:
            pass
    return attrs

cdef dict _get_base_attrs(elem):
    """Get just the attributes in _ParserElementBase, even if elem's class overrides them."""
    cdef dict attrs = {}
    for name in _element_slots:
        try:
            attrs[name] = _ParserElementBase.__dict__[name].__get__(elem, type(elem))
        except AttributeError:
            pass
    return attrs

def _new_element(base_attrs, cls, *args):
    """Make a new element with the given attributes in _ParserElementBase, for unpickling. (These can't contain the element,
    since it doesn't exist yet, so pickling a class with its own __getstate__ or __setstate__ doesn't work in a grammar that's
    recursive through it.)"""
    elem = _copyreg_newobj(cls, *args)
    for name, value in base_attrs.items():
        _ParserElementBase.__dict__[name].__set__(elem, value)
    return elem

cdef _set_class(elem, cls):
    """Set elem.__class__ to one of cPyparsing's own classes."""
    elem.__class__ = cls
    # (if the class that it had before overrides any of the attributes in _ParserElementBase, then they're in its __dict__)
    elem_dict = elem.__dict__
    for name in _element_slots:
        if name in elem_dict:
            setattr(elem, name, elem_dict.pop(name))

cdef object _get_class_attr(cls, name):
    """Get cls.name, but without binding it or turning it into an unbound method."""
    for base in cls.__mro__:
        # (only looking it up once, since another thread could be deleting it)
        attr = base.__dict__.get(name, _no_attr)
        if attr is not _no_attr:
            return attr
    return None

cdef object _no_attr = object()

# maps classes to what _get_copy_info returns for them
cdef dict _copy_infos = {}

cdef tuple _get_copy_info(cls):
    """Get whether the given subclass of ParserElement customizes how it's copied, and a list of the names of the attributes
    that it has in __slots__."""
    info = _get_from_dict(_copy_infos, cls)
    if info is None:
        if len(_copy_infos) >= _MAX_CLASSES:
            _copy_infos.clear()
        custom = any(
            _get_class_attr(cls, name) is not _get_class_attr(_ParserElement_cls, name)
            for name in ("__new__", "__reduce__", "__reduce_ex__", "__getnewargs__", "__getstate__", "__setstate__")
        )
        info = _copy_infos[cls] = (custom, _copyreg_slotnames(cls))
    return info

cdef object _copy_element(_ParserElementBase elem, slot_names):
    """Equivalent to what copy.copy(elem) would do if all of elem's attributes were in its __dict__, other than the ones
    with the given names."""
    cdef _ParserElementBase cpy = <_ParserElementBase>_cPyparsing_tp_new_of(_ParserElementBase, type(elem), _empty_tuple)
    cpy.__dict__.update(elem.__dict__)
    _lock()
    cpy.c_parseAction = elem.c_parseAction
    cpy.c_failAction = elem.c_failAction
    cpy.c_resultsName = elem.c_resultsName
    cpy.saveAsList = elem.saveAsList
    cpy.modalResults = elem.modalResults
    cpy.c_skipWhitespace = elem.c_skipWhitespace
    cpy.c_whiteChars = elem.c_whiteChars
    cpy.c_ignoreExprs = elem.c_ignoreExprs
    cpy.c_debug = elem.c_debug
    cpy.mayIndexError = elem.mayIndexError
    cpy.c_errmsg = elem.c_errmsg
    cpy.c_callPreparse = elem.c_callPreparse
    cpy.callDuringTry = elem.callDuringTry
    cpy.c_expr = elem.c_expr
    cpy.c_exprs = elem.c_exprs
    _unlock()
    for name in slot_names:
        if hasattr(elem, name):
            setattr(cpy, name, getattr(elem, name))
    return cpy

class ParserElement(_ParserElementBase):
    """Abstract base level parser element class."""
    # [CPYPARSING] for skipping elements that can't start with the character that they'd be tried at without having to know
    #  what they're written in Python for: set pureActions to True on an element if its parse actions don't do anything that
    #  anything can notice other than through what they return (which is only about the parse actions that it has then), and
    #  failsLikeExpr on a subclass of ParseElementEnhance with its own parseImpl if, whenever parsing expr there fails
    #  without getting anywhere, its parseImpl fails too, without having done anything that anything can notice
    pureActions = False
    failsLikeExpr = False
    DEFAULT_WHITE_CHARS = " \n\t\r"
    verbose_stacktrace = False

    @staticmethod
    def setDefaultWhitespaceChars(chars):
        r"""
        Overrides the default whitespace chars

        Example::

            # default whitespace chars are space, <TAB> and newline
            OneOrMore(Word(alphas)).parseString("abc def\nghi jkl")  # -> ['abc', 'def', 'ghi', 'jkl']

            # change to just treat newline as significant
            ParserElement.setDefaultWhitespaceChars(" \t")
            OneOrMore(Word(alphas)).parseString("abc def\nghi jkl")  # -> ['abc', 'def']
        """
        ParserElement.DEFAULT_WHITE_CHARS = chars

    @staticmethod
    def inlineLiteralsUsing(cls):
        """
        Set class to be used for inclusion of string literals into a parser.

        Example::

            # default literal class used is Literal
            integer = Word(nums)
            date_str = integer("year") + '/' + integer("month") + '/' + integer("day")

            date_str.parseString("1999/12/31")  # -> ['1999', '/', '12', '/', '31']


            # change to Suppress
            ParserElement.inlineLiteralsUsing(Suppress)
            date_str = integer("year") + '/' + integer("month") + '/' + integer("day")

            date_str.parseString("1999/12/31")  # -> ['1999', '12', '31']
        """
        ParserElement._literalStringClass = cls

    @classmethod
    def _trim_traceback(cls, tb):
        while tb.tb_next:
            tb = tb.tb_next
        return tb

    # [CPYPARSING] add collectParseElements
    _all_parse_elements = None
    parse_element_index = None
    @staticmethod
    def collectParseElements():
        ParserElement._all_parse_elements = []
        return ParserElement._all_parse_elements

    def __init__(self, savelist=False):
        self.parseAction = _WatchedList()  # [CPYPARSING] (the attributes that parsing uses are in _ParserElementBase)
        self.failAction = None
        # ~ self.name = "<unknown>"  # don't define self.name, let subclasses try/except upcall
        self.strRepr = None
        self.resultsName = None
        self.saveAsList = savelist
        self.skipWhitespace = True
        self.whiteChars = _WatchedSet(ParserElement.DEFAULT_WHITE_CHARS)  # [CPYPARSING]
        self.copyDefaultWhiteChars = True
        self.mayReturnEmpty = False # used when checking for left-recursion
        self.keepTabs = False
        self.ignoreExprs = _WatchedList()  # [CPYPARSING]
        self.debug = False
        self.streamlined = False
        self.mayIndexError = True # used to optimize exception handling for subclasses that don't advance parse index
        self.errmsg = ""
        self.modalResults = True # used to mark results names as modal (report only last) or cumulative (list all)
        self.debugActions = (None, None, None)  # custom debug actions
        self.re = None
        self.callPreparse = True # used to avoid redundant calls to preParse
        self.callDuringTry = False
        # [CPYPARSING] collect parse element indices
        if ParserElement._all_parse_elements is not None:
            self.parse_element_index = len(ParserElement._all_parse_elements)
            ParserElement._all_parse_elements.append(wkref(self))

    def copy(self):
        """
        Make a copy of this :class:`ParserElement`.  Useful for defining
        different parse actions for the same parsing pattern, using copies of
        the original parse element.

        Example::

            integer = Word(nums).setParseAction(lambda toks: int(toks[0]))
            integerK = integer.copy().addParseAction(lambda toks: toks[0] * 1024) + Suppress("K")
            integerM = integer.copy().addParseAction(lambda toks: toks[0] * 1024 * 1024) + Suppress("M")

            print(OneOrMore(integerK | integerM | integer).parseString("5K 100 640K 256M"))

        prints::

            [5120, 100, 655360, 268435456]

        Equivalent form of ``expr.copy()`` is just ``expr()``::

            integerM = integer().addParseAction(lambda toks: toks[0] * 1024 * 1024) + Suppress("M")
        """
        cpy = copy.copy(self)  # [CPYPARSING] (see __copy__)
        cpy.parseAction = self.parseAction[:]
        cpy.ignoreExprs = self.ignoreExprs[:]
        if self.copyDefaultWhiteChars:
            cpy.whiteChars = ParserElement.DEFAULT_WHITE_CHARS
        # [CPYPARSING] get new parse element index
        if ParserElement._all_parse_elements is not None:
            cpy.parse_element_index = len(ParserElement._all_parse_elements)
            ParserElement._all_parse_elements.append(wkref(cpy))
        return cpy

    # [CPYPARSING] support copying and pickling the attributes in _ParserElementBase
    def __copy__(self):
        custom, slot_names = _get_copy_info(type(self))
        if not custom:
            return _copy_element(self, slot_names)
        # do what copy.copy would do without this method
        reduced = self.__reduce_ex__(4 if PY_3 else 2)
        if isinstance(reduced, basestring):
            return self
        cpy = reduced[0](*reduced[1])
        if len(reduced) > 2 and reduced[2] is not None:
            cpy.__setstate__(reduced[2])
        return cpy

    def __reduce__(self):
        args = (type(self),)
        if hasattr(self, "__getnewargs__"):
            args += tuple(self.__getnewargs__())
        state = self.__getstate__()
        if any(_get_class_attr(type(self), name) is not ParserElement.__dict__[name] for name in ("__getstate__", "__setstate__")):
            # (if they only use __dict__, then they don't know about the attributes in _ParserElementBase)
            base_attrs = _get_base_attrs(self)
            if isinstance(state, dict):
                base_attrs.update((name, value) for name, value in state.items() if name in base_attrs)
            return (_new_element, (base_attrs,) + args, state)
        return (_copyreg_newobj, args, state)

    def __getstate__(self):
        attrs = _get_element_attrs(self)
        _, slot_names = _get_copy_info(type(self))
        if not slot_names:
            return attrs
        return attrs, {name: getattr(self, name) for name in slot_names if hasattr(self, name)}

    def __setstate__(self, state):
        # (what goes in __slots__ is kept apart, as copy and pickle usually would)
        for attrs in state if isinstance(state, tuple) else (state,):
            for name, value in (attrs or {}).items():
                setattr(self, name, value)

    def setName(self, name):
        """
        Define name for this expression, makes debugging and exception messages clearer.

        Example::

            Word(nums).parseString("ABC")  # -> Exception: Expected W:(0123...) (at char 0), (line:1, col:1)
            Word(nums).setName("integer").parseString("ABC")  # -> Exception: Expected integer (at char 0), (line:1, col:1)
        """
        self.name = name
        self.errmsg = "Expected " + self.name
        if __diag__.enable_debug_on_named_expressions:
            self.setDebug()
        return self

    def setResultsName(self, name, listAllMatches=False):
        """
        Define name for referencing matching tokens as a nested attribute
        of the returned parse results.
        NOTE: this returns a *copy* of the original :class:`ParserElement` object;
        this is so that the client can define a basic element, such as an
        integer, and reference it in multiple places with different names.

        You can also set results names using the abbreviated syntax,
        ``expr("name")`` in place of ``expr.setResultsName("name")``
        - see :class:`__call__`.

        Example::

            date_str = (integer.setResultsName("year") + '/'
                        + integer.setResultsName("month") + '/'
                        + integer.setResultsName("day"))

            # equivalent form:
            date_str = integer("year") + '/' + integer("month") + '/' + integer("day")
        """
        return self._setResultsName(name, listAllMatches)

    def _setResultsName(self, name, listAllMatches=False):
        newself = self.copy()
        if name.endswith("*"):
            name = name[:-1]
            listAllMatches = True
        newself.resultsName = name
        newself.modalResults = not listAllMatches
        return newself

    def setBreak(self, breakFlag=True):
        """Method to invoke the Python pdb debugger when this element is
           about to be parsed. Set ``breakFlag`` to True to enable, False to
           disable.
        """
        if breakFlag:
            _parseMethod = self._parse
            def breaker(instring, loc, doActions=True, callPreParse=True):
                import pdb
                # this call to pdb.set_trace() is intentional, not a checkin error
                pdb.set_trace()
                return _parseMethod(instring, loc, doActions, callPreParse)
            breaker._originalParseMethod = _parseMethod
            self._parse = breaker
        else:
            if hasattr(self._parse, "_originalParseMethod"):
                self._parse = self._parse._originalParseMethod
        return self

    def setParseAction(self, *fns, **kwargs):
        """
        Define one or more actions to perform when successfully matching parse element definition.
        Parse action fn is a callable method with 0-3 arguments, called as ``fn(s, loc, toks)`` ,
        ``fn(loc, toks)`` , ``fn(toks)`` , or just ``fn()`` , where:

        - s   = the original string being parsed (see note below)
        - loc = the location of the matching substring
        - toks = a list of the matched tokens, packaged as a :class:`ParseResults` object

        If the functions in fns modify the tokens, they can return them as the return
        value from fn, and the modified list of tokens will replace the original.
        Otherwise, fn does not need to return any value.

        If None is passed as the parse action, all previously added parse actions for this
        expression are cleared.

        Optional keyword arguments:
        - callDuringTry = (default= ``False``) indicate if parse action should be run during lookaheads and alternate testing

        Note: the default parsing behavior is to expand tabs in the input string
        before starting the parsing process.  See :class:`parseString for more
        information on parsing strings containing ``<TAB>`` s, and suggested
        methods to maintain a consistent view of the parsed string, the parse
        location, and line and column positions within the parsed string.

        Example::

            integer = Word(nums)
            date_str = integer + '/' + integer + '/' + integer

            date_str.parseString("1999/12/31")  # -> ['1999', '/', '12', '/', '31']

            # use parse action to convert to ints at parse time
            integer = Word(nums).setParseAction(lambda toks: int(toks[0]))
            date_str = integer + '/' + integer + '/' + integer

            # note that integer fields are now ints, not strings
            date_str.parseString("1999/12/31")  # -> [1999, '/', 12, '/', 31]
        """
        if list(fns) == [None,]:
            self.parseAction = _WatchedList()  # [CPYPARSING]
        else:
            if not all(callable(fn) for fn in fns):
                raise TypeError("parse actions must be callable")
            self.parseAction = _WatchedList(map(_trim_arity, list(fns)))  # [CPYPARSING]
            if self.pureActions:  # [CPYPARSING]
                self.pureActions = False
            self.callDuringTry = kwargs.get("callDuringTry", False)
        return self

    def addParseAction(self, *fns, **kwargs):
        """
        Add one or more parse actions to expression's list of parse actions. See :class:`setParseAction`.

        See examples in :class:`copy`.
        """
        self.parseAction += list(map(_trim_arity, list(fns)))
        if self.pureActions:  # [CPYPARSING]
            self.pureActions = False
        self.callDuringTry = self.callDuringTry or kwargs.get("callDuringTry", False)
        return self

    def addCondition(self, *fns, **kwargs):
        """Add a boolean predicate function to expression's list of parse actions. See
        :class:`setParseAction` for function call signatures. Unlike ``setParseAction``,
        functions passed to ``addCondition`` need to return boolean success/fail of the condition.

        Optional keyword arguments:
        - message = define a custom message to be used in the raised exception
        - fatal   = if True, will raise ParseFatalException to stop parsing immediately; otherwise will raise ParseException

        Example::

            integer = Word(nums).setParseAction(lambda toks: int(toks[0]))
            year_int = integer.copy()
            year_int.addCondition(lambda toks: toks[0] >= 2000, message="Only support years 2000 and later")
            date_str = year_int + '/' + integer + '/' + integer

            result = date_str.parseString("1999/12/31")  # -> Exception: Only support years 2000 and later (at char 0), (line:1, col:1)
        """
        for fn in fns:
            self.parseAction.append(conditionAsParseAction(fn, message=kwargs.get('message'),
                                                           fatal=kwargs.get('fatal', False)))

        # [CPYPARSING]
        if self.pureActions:
            self.pureActions = False
        self.callDuringTry = self.callDuringTry or kwargs.get("callDuringTry", False)
        return self

    def setFailAction(self, fn):
        """Define action to perform if parsing fails at this expression.
           Fail acton fn is a callable function that takes the arguments
           ``fn(s, loc, expr, err)`` where:
           - s = string being parsed
           - loc = location where expression match was attempted and failed
           - expr = the parse expression that failed
           - err = the exception thrown
           The function returns no value.  It may throw :class:`ParseFatalException`
           if it is desired to stop parsing immediately."""
        self.failAction = fn
        return self

    # # [CPYPARSING] make safe
    # @returns_excs
    # def _skipIgnorables(self, instring, loc):
    #     exprsFound = True
    #     while exprsFound:
    #         exprsFound = False
    #         for e in self.ignoreExprs:
    #             while 1:
    #                 try:
    #                     got = maybe_make_safe(e._parse)(instring, loc)
    #                 except Exception as exc:
    #                     got = exc
    #                 if isinstance(got, ParseException):
    #                     break
    #                 if isinstance(got, Exception):
    #                     return got
    #                 loc, dummy = got
    #                 exprsFound = True
    #     return loc
    def _skipIgnorables(self, instring, loc):
        exprsFound = True
        while exprsFound:
            exprsFound = False
            for e in self.ignoreExprs:
                try:
                    while 1:
                        loc, dummy = e._parse(instring, loc)
                        exprsFound = True
                except ParseException:
                    pass
        return loc

    def preParse(self, instring, loc):
        if self.ignoreExprs:
            loc = self._skipIgnorables(instring, loc)

        if self.skipWhitespace:
            wt = self.whiteChars
            # [CPYPARSING] skip whitespace using C-level indices
            if type(loc) is int:
                return _skip_whitespace(instring, loc, wt)
            instrlen = len(instring)
            while loc < instrlen and instring[loc] in wt:
                loc += 1

        return loc

    def parseImpl(self, instring, loc, doActions=True):
        return loc, []

    def postParse(self, instring, loc, tokenlist):
        return tokenlist

    # # [CPYPARSING] make safe
    # # ~ @profile
    # @returns_excs
    # def _parseNoCache(self, instring, loc, doActions=True, callPreParse=True):
    #     # [CPYPARSING] TRY, MATCH, FAIL are constants
    #     debugging = (self.debug)  # and doActions)

    #     if debugging or self.failAction:
    #         # ~ print ("Match", self, "at loc", loc, "(%d, %d)" % (lineno(loc, instring), col(loc, instring)))
    #         if self.debugActions[TRY]:
    #             self.debugActions[TRY](instring, loc, self)
    #         got_error = None
    #         try:
    #             if callPreParse and self.callPreparse:
    #                 preloc = self.preParse(instring, loc)
    #             else:
    #                 preloc = loc
    #             tokensStart = preloc
    #             try:
    #                 got = maybe_make_safe(self.parseImpl)(instring, preloc, doActions)
    #             except Exception as exc:
    #                 got = exc
    #             if (self.mayIndexError or preloc >= len(instring)) and isinstance(got, IndexError):
    #                 got_error = ParseException(instring, len(instring), self.errmsg, self)
    #             elif isinstance(got, Exception):
    #                 got_error = got
    #             else:
    #                 loc, tokens = got
    #         except Exception as err:
    #             got_error = err
    #         if got_error is not None:
    #             # ~ print ("Exception raised:", got_error)
    #             if self.debugActions[FAIL]:
    #                 self.debugActions[FAIL](instring, tokensStart, self, got_error)
    #             if self.failAction:
    #                 self.failAction(instring, tokensStart, self, got_error)
    #             return got_error
    #     else:
    #         if callPreParse and self.callPreparse:
    #             preloc = self.preParse(instring, loc)
    #         else:
    #             preloc = loc
    #         tokensStart = preloc
    #         try:
    #             got = maybe_make_safe(self.parseImpl)(instring, preloc, doActions)
    #         except Exception as exc:
    #             got = exc
    #         if (self.mayIndexError or preloc >= len(instring)) and isinstance(got, IndexError):
    #             return ParseException(instring, len(instring), self.errmsg, self)
    #         elif isinstance(got, Exception):
    #             return got
    #         else:
    #             loc, tokens = got

    #     tokens = self.postParse(instring, loc, tokens)

    #     retTokens = ParseResults(tokens, self.resultsName, asList=self.saveAsList, modal=self.modalResults)
    #     if self.parseAction and (doActions or self.callDuringTry):
    #         if debugging:
    #             try:
    #                 for fn in self.parseAction:
    #                     try:
    #                         tokens = fn(instring, tokensStart, retTokens)
    #                     except IndexError as parse_action_exc:
    #                         exc = ParseException("exception raised in parse action")
    #                         exc.__cause__ = parse_action_exc
    #                         raise exc

    #                     if tokens is not None and tokens is not retTokens:
    #                         retTokens = ParseResults(tokens,
    #                                                   self.resultsName,
    #                                                   asList=self.saveAsList and isinstance(tokens, (ParseResults, list)),
    #                                                   modal=self.modalResults)
    #             except Exception as err:
    #                 # ~ print "Exception raised in user parse action:", err
    #                 if self.debugActions[FAIL]:
    #                     self.debugActions[FAIL](instring, tokensStart, self, err)
    #                 raise
    #         else:
    #             for fn in self.parseAction:
    #                 try:
    #                     tokens = fn(instring, tokensStart, retTokens)
    #                 except IndexError as parse_action_exc:
    #                     exc = ParseException("exception raised in parse action")
    #                     exc.__cause__ = parse_action_exc
    #                     raise exc

    #                 if tokens is not None and tokens is not retTokens:
    #                     retTokens = ParseResults(tokens,
    #                                               self.resultsName,
    #                                               asList=self.saveAsList and isinstance(tokens, (ParseResults, list)),
    #                                               modal=self.modalResults)
    #     if debugging:
    #         # ~ print ("Matched", self, "->", retTokens.asList())
    #         if self.debugActions[MATCH]:
    #             self.debugActions[MATCH](instring, tokensStart, loc, self, retTokens)

    #     return loc, retTokens
    def _parseNoCache(self, instring, loc, doActions=True, callPreParse=True):
        # [CPYPARSING] use the C-level parser
        return _parse_from_python(self, instring, loc, doActions, callPreParse, _MODE_NO_CACHE)


    # # [CPYPARSING] make safe
    # @returns_excs
    # def tryParse(self, instring, loc):
    #     try:
    #         got = maybe_make_safe(self._parse)(instring, loc, doActions=False)
    #     except Exception as exc:
    #         got = exc
    #     if isinstance(got, ParseFatalException):
    #         return ParseException(instring, loc, self.errmsg, self)
    #     elif isinstance(got, Exception):
    #         return got
    #     else:
    #         return got[0]
    def tryParse(self, instring, loc):
        try:
            return self._parse(instring, loc, doActions=False)[0]
        except ParseFatalException:
            raise _new_ParseException(instring, loc, self.errmsg, self)

    def canParseNext(self, instring, loc):
        try:
            self.tryParse(instring, loc)
        except (ParseException, IndexError):
            return False
        else:
            return True

    # [CPYPARSING] caches are globals

    # argument cache for optimizing repeated calls when backtracking through recursive expressions
    packrat_cache = {} # this is set later by enabledPackrat(); this is here so that resetCache() doesn't fail
    # [CPYPARSING] remove lock
    # packrat_cache_lock = RLock()
    packrat_cache_stats = [0, 0]
    # [CPYPARSING] add packrat_context
    packrat_context = None

    # # [CPYPARSING] make safe
    # # this method gets repeatedly called during backtracking with the same arguments -
    # # we can cache these arguments and save ourselves the trouble of re-parsing the contained expression
    # @returns_excs
    # def _parseCache(self, instring, loc, doActions=True, callPreParse=True):
    #     # [CPYPARSING] HIT, MISS are constants
    #     # [CPYPARSING] include packrat_context, merge callPreParse and doActions
    #     lookup = (self, instring, loc, callPreParse | doActions << 1, ParserElement.packrat_context)
    #     with ParserElement.packrat_cache_lock:
    #         cache = ParserElement.packrat_cache
    #         value = cache.get(lookup)
    #         if value is cache.not_in_cache:
    #             ParserElement.packrat_cache_stats[MISS] += 1
    #             try:
    #                 value = maybe_make_safe(self._parseNoCache)(instring, loc, doActions, callPreParse)
    #             except Exception as exc:
    #                 value = exc
    #             if isinstance(value, ParseBaseException):
    #                 # cache a copy of the exception, without the traceback
    #                 cache.set(lookup, value.__class__(*value.args))
    #                 return value
    #             elif isinstance(value, Exception):
    #                 return value
    #             else:
    #                 cache.set(lookup, (value[0], value[1].copy()))
    #                 return value
    #         else:
    #             ParserElement.packrat_cache_stats[HIT] += 1
    #             if isinstance(value, Exception):
    #                 return value
    #             return value[0], value[1].copy()
    # [CPYPARSING] remove lock
    def _parseCache(self, instring, loc, doActions=True, callPreParse=True):
        # [CPYPARSING] use the C-level parser
        return _parse_from_python(self, instring, loc, doActions, callPreParse, _MODE_PACKRAT)

    # [CPYPARSING] add _update_furthest_loc_for_regex
    def _update_furthest_loc_for_regex(self, instring, loc, flags=0):
        if ParserElement._incrementalEnabled:
            if flags & re.MULTILINE:
                if __diag__.warn_on_incremental_multiline_regex:
                    warnings.warn("found multiline regex during incremental parsing; will hurt performance: " + repr(self), SyntaxWarning, stacklevel=1)
                ParserElement._furthest_locs[instring] = len(instring) - 1
            else:
                next_linebreak_loc = instring.find("\n", loc)
                if next_linebreak_loc < 0:
                    next_linebreak_loc = len(instring) - 1
                ParserElement._furthest_locs[instring] = max(ParserElement._furthest_locs[instring], next_linebreak_loc)

    # [CPYPARSING] add _parseIncremental
    def _parseIncremental(self, instring, loc, doActions=True, callPreParse=True):
        """Version of ParserElement._parseCache that can reuse caches from common prefix/suffix parses.
        Note that unlike _parseCache, _parseIncremental is not thread-safe (it doesn't crash, but what
        getIncrementalHighestLoc returns could be wrong)."""
        return _parse_from_python(self, instring, loc, doActions, callPreParse, _MODE_INCREMENTAL)

    _parse = _parseNoCache

    @staticmethod
    def resetCache():
        # [CPYPARSING] don't reset in incremental mode
        if ParserElement._incrementalEnabled and not ParserElement._incrementalWithResets:
            return
        ParserElement.packrat_cache.clear()
        ParserElement.packrat_cache_stats[:] = [0] * len(ParserElement.packrat_cache_stats)
        # [CPYPARSING] reset incremental attributes
        if ParserElement._incrementalEnabled:
            ParserElement._instring_prefixes_and_suffixes = {}
            ParserElement._furthest_locs = defaultdict(int)
            ParserElement._incremental_highest_locs = {}

    # [CPYPARSING] add enableIncremental
    _incrementalEnabled = False
    _incrementalWithResets = False
    # [CPYPARSING] incremental mode caches (result, furthest loc, highest loc offset, usefullness obj) for each lookup,
    #  where the highest loc offset is how far past the lookup's loc the highest loc that the parse, any parse it did,
    #  and any parse whose result it reused, started at was (see _incremental_highest_loc)
    # [CPYPARSING] how far the latest parse of each string got in incremental mode (see getIncrementalHighestLoc)
    _incremental_highest_locs = {}
    @staticmethod
    def enableIncremental(
        cache_size_limit=None,
        still_reset_cache=False,
        cache_successes=True,  # experimentally determined
        hybrid_mode=False,
    ):
        """Enable incremental parsing mode where caches from common prefix/suffix parses are reused.

        Note that incremental mode does not fully preserve parse exception error messages."""
        assert not (not cache_successes and hybrid_mode), "hybrid_mode requires cache_successes"

        if not ParserElement._incrementalEnabled:
            ParserElement._incrementalEnabled = True

            # force reenable packrat to clear the cache and ensure we're using the correct cache_size_limit
            ParserElement._packratEnabled = False
            ParserElement.enablePackrat(cache_size_limit=cache_size_limit)

            # forcibly reset the cache for incremental mode
            ParserElement._incrementalWithResets = True
            ParserElement.resetCache()

            ParserElement._parse = ParserElement._parseIncremental

        ParserElement._incrementalWithResets = still_reset_cache
        ParserElement._incremental_cache_successes = cache_successes
        ParserElement._incremental_hybrid_mode = hybrid_mode

    # [CPYPARSING] add getIncrementalHighestLoc
    @staticmethod
    def getIncrementalHighestLoc(instring):
        """In incremental mode, get the highest loc that the parses that have ended (so far, if it's still going on) in
        the latest call to parseString or scanString on instring started at, counting all the parses that made the
        results it reused (or None if parsing instring in incremental mode hasn't recorded one).

        That's the same as the highest loc in the packrat cache for instring without incremental mode (where every
        parse that's ended is in the cache), which tells how far parsing got (for reporting where a syntax error is,
        say), but which the cache doesn't tell in incremental mode, since that doesn't cache the parses that a reused
        result skipped."""
        highest_loc = ParserElement._incremental_highest_locs.get(instring)
        # if a call parsing instring is going on, the calls parsing it that have ended since the outermost one started
        #  haven't been recorded yet
        if _incremental_highest_instring is not None and (
            _incremental_highest_instring is instring
            or _incremental_highest_instring == instring
        ):
            if highest_loc is None or _incremental_running_highest_loc > highest_loc:
                highest_loc = _incremental_running_highest_loc
        return highest_loc

    @staticmethod
    def getIncrementalInfo():
        if ParserElement._incrementalEnabled:
            return {
                "still_reset_cache": ParserElement._incrementalWithResets,
                "cache_successes": ParserElement._incremental_cache_successes,
                "hybrid_mode": ParserElement._incremental_hybrid_mode,
            }
        else:
            return {
                "still_reset_cache": ParserElement._incrementalWithResets,
            }

    _packratEnabled = False
    @staticmethod
    def enablePackrat(cache_size_limit=128):
        """Enables "packrat" parsing, which adds memoizing to the parsing logic.
           Repeated parse attempts at the same string location (which happens
           often in many complex grammars) can immediately return a cached value,
           instead of re-executing parsing/validating code.  Memoizing is done of
           both valid results and parsing exceptions.

           Parameters:

           - cache_size_limit - (default= ``128``) - if an integer value is provided
             will limit the size of the packrat cache; if None is passed, then
             the cache size will be unbounded; if 0 is passed, the cache will
             be effectively disabled.

           This speedup may break existing programs that use parse actions that
           have side-effects.  For this reason, packrat parsing is disabled when
           you first import pyparsing.  To activate the packrat feature, your
           program must call the class method :class:`ParserElement.enablePackrat`.
           For best results, call ``enablePackrat()`` immediately after
           importing pyparsing.

           Example::

               import pyparsing
               pyparsing.ParserElement.enablePackrat()
        """
        if not ParserElement._packratEnabled:
            ParserElement._packratEnabled = True
            if cache_size_limit is None:
                ParserElement.packrat_cache = _UnboundedCache()
            else:
                ParserElement.packrat_cache = _FifoCache(cache_size_limit)
            ParserElement._parse = ParserElement._parseCache

    # [CPYPARSING] add returnLoc
    def parseString(self, instring, parseAll=False, returnLoc=False):
        """
        Execute the parse expression with the given string.
        This is the main interface to the client code, once the complete
        expression has been built.

        Returns the parsed data as a :class:`ParseResults` object, which may be
        accessed as a list, or as a dict or object with attributes if the given parser
        includes results names.

        If you want the grammar to require that the entire input string be
        successfully parsed, then set ``parseAll`` to True (equivalent to ending
        the grammar with ``StringEnd()``).

        Note: ``parseString`` implicitly calls ``expandtabs()`` on the input string,
        in order to report proper column numbers in parse actions.
        If the input string contains tabs and
        the grammar uses parse actions that use the ``loc`` argument to index into the
        string being parsed, you can ensure you have a consistent view of the input
        string by:

        - calling ``parseWithTabs`` on your grammar before calling ``parseString``
          (see :class:`parseWithTabs`)
        - define your parse action using the full ``(s, loc, toks)`` signature, and
          reference the input string using the parse action's ``s`` argument
        - explictly expand the tabs in your input string before calling
          ``parseString``

        Example::

            Word('a').parseString('aaaaabaaa')  # -> ['aaaaa']
            Word('a').parseString('aaaaabaaa', parseAll=True)  # -> Exception: Expected end of text
        """
        _check_methods()  # [CPYPARSING]
        ParserElement.resetCache()
        _streamline_to_parse(self)  # [CPYPARSING]
        if not self.keepTabs:
            instring = instring.expandtabs()
        # [CPYPARSING] start over recording how far parsing instring gets (see getIncrementalHighestLoc)
        if ParserElement._incrementalEnabled:
            ParserElement._incremental_highest_locs.pop(instring, None)
        try:
            loc, tokens = self._parse(instring, 0)
            if parseAll:
                loc = self.preParse(instring, loc)
                se = Empty() + StringEnd()
                se._parse(instring, loc)
        except ParseBaseException as exc:
            if ParserElement.verbose_stacktrace:
                raise
            else:
                # catch and re-raise exception from here, clearing out pyparsing internal stack trace
                if getattr(exc, '__traceback__', None) is not None:
                    exc.__traceback__ = self._trim_traceback(exc.__traceback__)
                raise exc
        else:
            # [CPYPARSING] implement returnLoc
            if returnLoc:
                return loc, tokens
            return tokens

    # [CPYPARSING] add maxStartLoc
    def scanString(self, instring, maxMatches=_MAX_INT, overlap=False, maxStartLoc=None):
        """
        Scan the input string for expression matches.  Each match will return the
        matching tokens, start location, and end location.  May be called with optional
        ``maxMatches`` argument, to clip scanning after 'n' matches are found.  If
        ``overlap`` is specified, then overlapping matches will be reported.

        Note that the start and end locations are reported relative to the string
        being parsed.  See :class:`parseString` for more information on parsing
        strings with embedded tabs.

        Example::

            source = "sldjf123lsdjjkf345sldkjf879lkjsfd987"
            print(source)
            for tokens, start, end in Word(alphas).scanString(source):
                print(' '*start + '^'*(end-start))
                print(' '*start + tokens[0])

        prints::

            sldjf123lsdjjkf345sldkjf879lkjsfd987
            ^^^^^
            sldjf
                    ^^^^^^^
                    lsdjjkf
                              ^^^^^^
                              sldkjf
                                       ^^^^^^
                                       lkjsfd
        """
        _check_methods()  # [CPYPARSING]
        _streamline_to_parse(self)  # [CPYPARSING]

        if not self.keepTabs:
            instring = _ustr(instring).expandtabs()
        instrlen = len(instring)
        # [CPYPARSING] use maxStartLoc
        if maxStartLoc is not None:
            instrlen = min(instrlen, maxStartLoc)
        loc = 0
        preparseFn = self.preParse
        parseFn = self._parse
        ParserElement.resetCache()
        # [CPYPARSING] start over recording how far parsing instring gets (see getIncrementalHighestLoc)
        if ParserElement._incrementalEnabled:
            ParserElement._incremental_highest_locs.pop(instring, None)
        matches = 0
        try:
            while loc <= instrlen and matches < maxMatches:
                try:
                    preloc = preparseFn(instring, loc)
                    nextLoc, tokens = parseFn(instring, preloc, callPreParse=False)
                except ParseException:
                    loc = preloc + 1
                else:
                    if nextLoc > loc:
                        matches += 1
                        yield tokens, preloc, nextLoc
                        if overlap:
                            nextloc = preparseFn(instring, loc)
                            if nextloc > loc:
                                loc = nextLoc
                            else:
                                loc += 1
                        else:
                            loc = nextLoc
                    else:
                        loc = preloc + 1
        except ParseBaseException as exc:
            if ParserElement.verbose_stacktrace:
                raise
            else:
                # catch and re-raise exception from here, clearing out pyparsing internal stack trace
                if getattr(exc, '__traceback__', None) is not None:
                    exc.__traceback__ = self._trim_traceback(exc.__traceback__)
                raise exc

    # [CPYPARSING] add kwargs
    def transformString(self, instring, **kwargs):
        """
        Extension to :class:`scanString`, to modify matching text with modified tokens that may
        be returned from a parse action.  To use ``transformString``, define a grammar and
        attach a parse action to it that modifies the returned token list.
        Invoking ``transformString()`` on a target string will then scan for matches,
        and replace the matched text patterns according to the logic in the parse
        action.  ``transformString()`` returns the resulting transformed string.

        Example::

            wd = Word(alphas)
            wd.setParseAction(lambda toks: toks[0].title())

            print(wd.transformString("now is the winter of our discontent made glorious summer by this sun of york."))

        prints::

            Now Is The Winter Of Our Discontent Made Glorious Summer By This Sun Of York.
        """
        out = []
        lastE = 0
        # force preservation of <TAB>s, to minimize unwanted transformation of string, and to
        # keep string locs straight between transformString and scanString
        self.keepTabs = True
        try:
            # [CPYPARSING] pass kwargs
            for t, s, e in self.scanString(instring, **kwargs):
                out.append(instring[lastE:s])
                if t:
                    if isinstance(t, ParseResults):
                        out += t.asList()
                    elif isinstance(t, list):
                        out += t
                    else:
                        out.append(t)
                lastE = e
            out.append(instring[lastE:])
            out = [o for o in out if o]
            return "".join(map(_ustr, _flatten(out)))
        except ParseBaseException as exc:
            if ParserElement.verbose_stacktrace:
                raise
            else:
                # catch and re-raise exception from here, clearing out pyparsing internal stack trace
                if getattr(exc, '__traceback__', None) is not None:
                    exc.__traceback__ = self._trim_traceback(exc.__traceback__)
                raise exc

    def searchString(self, instring, maxMatches=_MAX_INT):
        """
        Another extension to :class:`scanString`, simplifying the access to the tokens found
        to match the given parse expression.  May be called with optional
        ``maxMatches`` argument, to clip searching after 'n' matches are found.

        Example::

            # a capitalized word starts with an uppercase letter, followed by zero or more lowercase letters
            cap_word = Word(alphas.upper(), alphas.lower())

            print(cap_word.searchString("More than Iron, more than Lead, more than Gold I need Electricity"))

            # the sum() builtin can be used to merge results into a single ParseResults object
            print(sum(cap_word.searchString("More than Iron, more than Lead, more than Gold I need Electricity")))

        prints::

            [['More'], ['Iron'], ['Lead'], ['Gold'], ['I'], ['Electricity']]
            ['More', 'Iron', 'Lead', 'Gold', 'I', 'Electricity']
        """
        try:
            return ParseResults([t for t, s, e in self.scanString(instring, maxMatches)])
        except ParseBaseException as exc:
            if ParserElement.verbose_stacktrace:
                raise
            else:
                # catch and re-raise exception from here, clearing out pyparsing internal stack trace
                if getattr(exc, '__traceback__', None) is not None:
                    exc.__traceback__ = self._trim_traceback(exc.__traceback__)
                raise exc

    def split(self, instring, maxsplit=_MAX_INT, includeSeparators=False):
        """
        Generator method to split a string using the given expression as a separator.
        May be called with optional ``maxsplit`` argument, to limit the number of splits;
        and the optional ``includeSeparators`` argument (default= ``False``), if the separating
        matching text should be included in the split results.

        Example::

            punc = oneOf(list(".,;:/-!?"))
            print(list(punc.split("This, this?, this sentence, is badly punctuated!")))

        prints::

            ['This', ' this', '', ' this sentence', ' is badly punctuated', '']
        """
        splits = 0
        last = 0
        for t, s, e in self.scanString(instring, maxMatches=maxsplit):
            yield instring[last:s]
            if includeSeparators:
                yield t[0]
            last = e
        yield instring[last:]

    def __add__(self, other):
        """
        Implementation of + operator - returns :class:`And`. Adding strings to a ParserElement
        converts them to :class:`Literal`s by default.

        Example::

            greet = Word(alphas) + "," + Word(alphas) + "!"
            hello = "Hello, World!"
            print (hello, "->", greet.parseString(hello))

        prints::

            Hello, World! -> ['Hello', ',', 'World', '!']

        ``...`` may be used as a parse expression as a short form of :class:`SkipTo`.

            Literal('start') + ... + Literal('end')

        is equivalent to:

            Literal('start') + SkipTo('end')("_skipped*") + Literal('end')

        Note that the skipped text is returned with '_skipped' as a results name,
        and to support having multiple skips in the same parser, the value returned is
        a list of all skipped text.
        """
        if other is Ellipsis:
            return _PendingSkip(self)

        if isinstance(other, basestring):
            other = self._literalStringClass(other)
        if not isinstance(other, ParserElement):
            warnings.warn("Cannot combine element of type %s with ParserElement" % type(other),
                          SyntaxWarning, stacklevel=2)
            return None
        return And([self, other])

    def __radd__(self, other):
        """
        Implementation of + operator when left operand is not a :class:`ParserElement`
        """
        if other is Ellipsis:
            return SkipTo(self)("_skipped*") + self

        if isinstance(other, basestring):
            other = self._literalStringClass(other)
        if not isinstance(other, ParserElement):
            warnings.warn("Cannot combine element of type %s with ParserElement" % type(other),
                          SyntaxWarning, stacklevel=2)
            return None
        return other + self

    def __sub__(self, other):
        """
        Implementation of - operator, returns :class:`And` with error stop
        """
        if isinstance(other, basestring):
            other = self._literalStringClass(other)
        if not isinstance(other, ParserElement):
            warnings.warn("Cannot combine element of type %s with ParserElement" % type(other),
                          SyntaxWarning, stacklevel=2)
            return None
        return self + And._ErrorStop() + other

    def __rsub__(self, other):
        """
        Implementation of - operator when left operand is not a :class:`ParserElement`
        """
        if isinstance(other, basestring):
            other = self._literalStringClass(other)
        if not isinstance(other, ParserElement):
            warnings.warn("Cannot combine element of type %s with ParserElement" % type(other),
                          SyntaxWarning, stacklevel=2)
            return None
        return other - self

    def __mul__(self, other):
        """
        Implementation of * operator, allows use of ``expr * 3`` in place of
        ``expr + expr + expr``.  Expressions may also me multiplied by a 2-integer
        tuple, similar to ``{min, max}`` multipliers in regular expressions.  Tuples
        may also include ``None`` as in:
         - ``expr*(n, None)`` or ``expr*(n, )`` is equivalent
              to ``expr*n + ZeroOrMore(expr)``
              (read as "at least n instances of ``expr``")
         - ``expr*(None, n)`` is equivalent to ``expr*(0, n)``
              (read as "0 to n instances of ``expr``")
         - ``expr*(None, None)`` is equivalent to ``ZeroOrMore(expr)``
         - ``expr*(1, None)`` is equivalent to ``OneOrMore(expr)``

        Note that ``expr*(None, n)`` does not raise an exception if
        more than n exprs exist in the input stream; that is,
        ``expr*(None, n)`` does not enforce a maximum number of expr
        occurrences.  If this behavior is desired, then write
        ``expr*(None, n) + ~expr``
        """
        if other is Ellipsis:
            other = (0, None)
        elif isinstance(other, tuple) and other[:1] == (Ellipsis,):
            other = ((0, ) + other[1:] + (None,))[:2]

        if isinstance(other, int):
            minElements, optElements = other, 0
        elif isinstance(other, tuple):
            other = tuple(o if o is not Ellipsis else None for o in other)
            other = (other + (None, None))[:2]
            if other[0] is None:
                other = (0, other[1])
            if isinstance(other[0], int) and other[1] is None:
                if other[0] == 0:
                    return ZeroOrMore(self)
                if other[0] == 1:
                    return OneOrMore(self)
                else:
                    return self * other[0] + ZeroOrMore(self)
            elif isinstance(other[0], int) and isinstance(other[1], int):
                minElements, optElements = other
                optElements -= minElements
            else:
                raise TypeError("cannot multiply 'ParserElement' and ('%s', '%s') objects", type(other[0]), type(other[1]))
        else:
            raise TypeError("cannot multiply 'ParserElement' and '%s' objects", type(other))

        if minElements < 0:
            raise ValueError("cannot multiply ParserElement by negative value")
        if optElements < 0:
            raise ValueError("second tuple value must be greater or equal to first tuple value")
        if minElements == optElements == 0:
            raise ValueError("cannot multiply ParserElement by 0 or (0, 0)")

        if optElements:
            def makeOptionalList(n):
                if n > 1:
                    return Optional(self + makeOptionalList(n - 1))
                else:
                    return Optional(self)
            if minElements:
                if minElements == 1:
                    ret = self + makeOptionalList(optElements)
                else:
                    ret = And([self] * minElements) + makeOptionalList(optElements)
            else:
                ret = makeOptionalList(optElements)
        else:
            if minElements == 1:
                ret = self
            else:
                ret = And([self] * minElements)
        return ret

    def __rmul__(self, other):
        return self.__mul__(other)

    def __or__(self, other):
        """
        Implementation of | operator - returns :class:`MatchFirst`
        """
        if other is Ellipsis:
            return _PendingSkip(self, must_skip=True)

        if isinstance(other, basestring):
            other = self._literalStringClass(other)
        if not isinstance(other, ParserElement):
            warnings.warn("Cannot combine element of type %s with ParserElement" % type(other),
                          SyntaxWarning, stacklevel=2)
            return None
        return MatchFirst([self, other])

    def __ror__(self, other):
        """
        Implementation of | operator when left operand is not a :class:`ParserElement`
        """
        if isinstance(other, basestring):
            other = self._literalStringClass(other)
        if not isinstance(other, ParserElement):
            warnings.warn("Cannot combine element of type %s with ParserElement" % type(other),
                          SyntaxWarning, stacklevel=2)
            return None
        return other | self

    def __xor__(self, other):
        """
        Implementation of ^ operator - returns :class:`Or`
        """
        if isinstance(other, basestring):
            other = self._literalStringClass(other)
        if not isinstance(other, ParserElement):
            warnings.warn("Cannot combine element of type %s with ParserElement" % type(other),
                          SyntaxWarning, stacklevel=2)
            return None
        return Or([self, other])

    def __rxor__(self, other):
        """
        Implementation of ^ operator when left operand is not a :class:`ParserElement`
        """
        if isinstance(other, basestring):
            other = self._literalStringClass(other)
        if not isinstance(other, ParserElement):
            warnings.warn("Cannot combine element of type %s with ParserElement" % type(other),
                          SyntaxWarning, stacklevel=2)
            return None
        return other ^ self

    def __and__(self, other):
        """
        Implementation of & operator - returns :class:`Each`
        """
        if isinstance(other, basestring):
            other = self._literalStringClass(other)
        if not isinstance(other, ParserElement):
            warnings.warn("Cannot combine element of type %s with ParserElement" % type(other),
                          SyntaxWarning, stacklevel=2)
            return None
        return Each([self, other])

    def __rand__(self, other):
        """
        Implementation of & operator when left operand is not a :class:`ParserElement`
        """
        if isinstance(other, basestring):
            other = self._literalStringClass(other)
        if not isinstance(other, ParserElement):
            warnings.warn("Cannot combine element of type %s with ParserElement" % type(other),
                          SyntaxWarning, stacklevel=2)
            return None
        return other & self

    def __invert__(self):
        """
        Implementation of ~ operator - returns :class:`NotAny`
        """
        return NotAny(self)

    def __iter__(self):
        # must implement __iter__ to override legacy use of sequential access to __getitem__ to
        # iterate over a sequence
        raise TypeError('%r object is not iterable' % self.__class__.__name__)

    def __getitem__(self, key):
        """
        use ``[]`` indexing notation as a short form for expression repetition:
         - ``expr[n]`` is equivalent to ``expr*n``
         - ``expr[m, n]`` is equivalent to ``expr*(m, n)``
         - ``expr[n, ...]`` or ``expr[n,]`` is equivalent
              to ``expr*n + ZeroOrMore(expr)``
              (read as "at least n instances of ``expr``")
         - ``expr[..., n]`` is equivalent to ``expr*(0, n)``
              (read as "0 to n instances of ``expr``")
         - ``expr[...]`` and ``expr[0, ...]`` are equivalent to ``ZeroOrMore(expr)``
         - ``expr[1, ...]`` is equivalent to ``OneOrMore(expr)``
         ``None`` may be used in place of ``...``.

        Note that ``expr[..., n]`` and ``expr[m, n]``do not raise an exception
        if more than ``n`` ``expr``s exist in the input stream.  If this behavior is
        desired, then write ``expr[..., n] + ~expr``.
       """

        # convert single arg keys to tuples
        try:
            if isinstance(key, str):
                key = (key,)
            iter(key)
        except TypeError:
            key = (key, key)

        if len(key) > 2:
            warnings.warn("only 1 or 2 index arguments supported ({0}{1})".format(key[:5],
                                                                                '... [{0}]'.format(len(key))
                                                                                if len(key) > 5 else ''))

        # clip to 2 elements
        ret = self * tuple(key[:2])
        return ret

    def __call__(self, name=None):
        """
        Shortcut for :class:`setResultsName`, with ``listAllMatches=False``.

        If ``name`` is given with a trailing ``'*'`` character, then ``listAllMatches`` will be
        passed as ``True``.

        If ``name` is omitted, same as calling :class:`copy`.

        Example::

            # these are equivalent
            userdata = Word(alphas).setResultsName("name") + Word(nums + "-").setResultsName("socsecno")
            userdata = Word(alphas)("name") + Word(nums + "-")("socsecno")
        """
        if name is not None:
            return self._setResultsName(name)
        else:
            return self.copy()

    def suppress(self):
        """
        Suppresses the output of this :class:`ParserElement`; useful to keep punctuation from
        cluttering up returned output.
        """
        return Suppress(self)

    def leaveWhitespace(self):
        """
        Disables the skipping of whitespace before matching the characters in the
        :class:`ParserElement`'s defined pattern.  This is normally only used internally by
        the pyparsing module, but may be needed in some whitespace-sensitive grammars.
        """
        self.skipWhitespace = False
        return self

    def setWhitespaceChars(self, chars):
        """
        Overrides the default whitespace chars
        """
        self.skipWhitespace = True
        self.whiteChars = chars
        self.copyDefaultWhiteChars = False
        return self

    def parseWithTabs(self):
        """
        Overrides default behavior to expand ``<TAB>``s to spaces before parsing the input string.
        Must be called before ``parseString`` when the input grammar contains elements that
        match ``<TAB>`` characters.
        """
        self.keepTabs = True
        return self

    def ignore(self, other):
        """
        Define expression to be ignored (e.g., comments) while doing pattern
        matching; may be called repeatedly, to define multiple comment or other
        ignorable patterns.

        Example::

            patt = OneOrMore(Word(alphas))
            patt.parseString('ablaj /* comment */ lskjd') # -> ['ablaj']

            patt.ignore(cStyleComment)
            patt.parseString('ablaj /* comment */ lskjd') # -> ['ablaj', 'lskjd']
        """
        if isinstance(other, basestring):
            other = Suppress(other)

        if isinstance(other, Suppress):
            if other not in self.ignoreExprs:
                self.ignoreExprs.append(other)
        else:
            self.ignoreExprs.append(Suppress(other.copy()))
        return self

    def setDebugActions(self, startAction, successAction, exceptionAction):
        """
        Enable display of debugging messages while doing pattern matching.
        """
        self.debugActions = (startAction or _defaultStartDebugAction,
                             successAction or _defaultSuccessDebugAction,
                             exceptionAction or _defaultExceptionDebugAction)
        self.debug = True
        return self

    def setDebug(self, flag=True):
        """
        Enable display of debugging messages while doing pattern matching.
        Set ``flag`` to True to enable, False to disable.

        Example::

            wd = Word(alphas).setName("alphaword")
            integer = Word(nums).setName("numword")
            term = wd | integer

            # turn on debugging for wd
            wd.setDebug()

            OneOrMore(term).parseString("abc 123 xyz 890")

        prints::

            Match alphaword at loc 0(1,1)
            Matched alphaword -> ['abc']
            Match alphaword at loc 3(1,4)
            Exception raised:Expected alphaword (at char 4), (line:1, col:5)
            Match alphaword at loc 7(1,8)
            Matched alphaword -> ['xyz']
            Match alphaword at loc 11(1,12)
            Exception raised:Expected alphaword (at char 12), (line:1, col:13)
            Match alphaword at loc 15(1,16)
            Exception raised:Expected alphaword (at char 15), (line:1, col:16)

        The output shown is that produced by the default debug actions - custom debug actions can be
        specified using :class:`setDebugActions`. Prior to attempting
        to match the ``wd`` expression, the debugging message ``"Match <exprname> at loc <n>(<line>,<col>)"``
        is shown. Then if the parse succeeds, a ``"Matched"`` message is shown, or an ``"Exception raised"``
        message is shown. Also note the use of :class:`setName` to assign a human-readable name to the expression,
        which makes debugging and exception messages easier to understand - for instance, the default
        name created for the :class:`Word` expression without calling ``setName`` is ``"W:(ABCD...)"``.
        """
        if flag:
            self.setDebugActions(_defaultStartDebugAction, _defaultSuccessDebugAction, _defaultExceptionDebugAction)
        else:
            self.debug = False
        return self

    def __str__(self):
        return self.name

    def __repr__(self):
        return _ustr(self)

    def streamline(self):
        self.streamlined = True
        self.strRepr = None
        return self

    def checkRecursion(self, parseElementList):
        pass

    def validate(self, validateTrace=None):
        """
        Check defined expressions for valid structure, check for infinite recursive definitions.
        """
        self.checkRecursion([])

    def parseFile(self, file_or_filename, parseAll=False):
        """
        Execute the parse expression on the given file or filename.
        If a filename is specified (instead of a file object),
        the entire file is opened, read, and closed before parsing.
        """
        try:
            file_contents = file_or_filename.read()
        except AttributeError:
            with open(file_or_filename, "r") as f:
                file_contents = f.read()
        try:
            return self.parseString(file_contents, parseAll)
        except ParseBaseException as exc:
            if ParserElement.verbose_stacktrace:
                raise
            else:
                # catch and re-raise exception from here, clearing out pyparsing internal stack trace
                if getattr(exc, '__traceback__', None) is not None:
                    exc.__traceback__ = self._trim_traceback(exc.__traceback__)
                raise exc

    def __eq__(self, other):
        if self is other:
            return True
        elif isinstance(other, basestring):
            return self.matches(other)
        elif isinstance(other, ParserElement):
            # [CPYPARSING] compile lazily compiled regexes first, so that elements compare the same way as if they'd
            #  been compiled when the elements were built (see _LazyRegexAttr)
            _compile_if_lazy(self)
            _compile_if_lazy(other)
            # [CPYPARSING] include the attributes in _ParserElementBase
            return _get_element_attrs(self) == _get_element_attrs(other)
        return False

    def __ne__(self, other):
        return not (self == other)

    # [CPYPARSING] hash by identity, like id(self), but without a Python-level call for every lookup in the packrat cache
    __hash__ = object.__hash__

    def __req__(self, other):
        return self == other

    def __rne__(self, other):
        return not (self == other)

    def matches(self, testString, parseAll=True):
        """
        Method for quick testing of a parser against a test string. Good for simple
        inline microtests of sub expressions while building up larger parser.

        Parameters:
         - testString - to test against this expression for a match
         - parseAll - (default= ``True``) - flag to pass to :class:`parseString` when running tests

        Example::

            expr = Word(nums)
            assert expr.matches("100")
        """
        try:
            self.parseString(_ustr(testString), parseAll=parseAll)
            return True
        except ParseBaseException:
            return False

    def runTests(self, tests, parseAll=True, comment='#',
                 fullDump=True, printResults=True, failureTests=False, postParse=None,
                 file=None):
        """
        Execute the parse expression on a series of test strings, showing each
        test, the parsed results or where the parse failed. Quick and easy way to
        run a parse expression against a list of sample strings.

        Parameters:
         - tests - a list of separate test strings, or a multiline string of test strings
         - parseAll - (default= ``True``) - flag to pass to :class:`parseString` when running tests
         - comment - (default= ``'#'``) - expression for indicating embedded comments in the test
              string; pass None to disable comment filtering
         - fullDump - (default= ``True``) - dump results as list followed by results names in nested outline;
              if False, only dump nested list
         - printResults - (default= ``True``) prints test output to stdout
         - failureTests - (default= ``False``) indicates if these tests are expected to fail parsing
         - postParse - (default= ``None``) optional callback for successful parse results; called as
              `fn(test_string, parse_results)` and returns a string to be added to the test output
         - file - (default=``None``) optional file-like object to which test output will be written;
              if None, will default to ``sys.stdout``

        Returns: a (success, results) tuple, where success indicates that all tests succeeded
        (or failed if ``failureTests`` is True), and the results contain a list of lines of each
        test's output

        Example::

            number_expr = pyparsing_common.number.copy()

            result = number_expr.runTests('''
                # unsigned integer
                100
                # negative integer
                -100
                # float with scientific notation
                6.02e23
                # integer with scientific notation
                1e-12
                ''')
            print("Success" if result[0] else "Failed!")

            result = number_expr.runTests('''
                # stray character
                100Z
                # missing leading digit before '.'
                -.100
                # too many '.'
                3.14.159
                ''', failureTests=True)
            print("Success" if result[0] else "Failed!")

        prints::

            # unsigned integer
            100
            [100]

            # negative integer
            -100
            [-100]

            # float with scientific notation
            6.02e23
            [6.02e+23]

            # integer with scientific notation
            1e-12
            [1e-12]

            Success

            # stray character
            100Z
               ^
            FAIL: Expected end of text (at char 3), (line:1, col:4)

            # missing leading digit before '.'
            -.100
            ^
            FAIL: Expected {real number with scientific notation | real number | signed integer} (at char 0), (line:1, col:1)

            # too many '.'
            3.14.159
                ^
            FAIL: Expected end of text (at char 4), (line:1, col:5)

            Success

        Each test string must be on a single line. If you want to test a string that spans multiple
        lines, create a test like this::

            expr.runTest(r"this is a test\\n of strings that spans \\n 3 lines")

        (Note that this is a raw string literal, you must include the leading 'r'.)
        """
        if isinstance(tests, basestring):
            tests = list(map(str.strip, tests.rstrip().splitlines()))
        if isinstance(comment, basestring):
            comment = Literal(comment)
        if file is None:
            file = sys.stdout
        print_ = file.write

        allResults = []
        comments = []
        success = True
        NL = Literal(r'\n').addParseAction(replaceWith('\n')).ignore(quotedString)
        BOM = u'\ufeff'
        for t in tests:
            if comment is not None and comment.matches(t, False) or comments and not t:
                comments.append(t)
                continue
            if not t:
                continue
            out = ['\n' + '\n'.join(comments) if comments else '', t]
            comments = []
            try:
                # convert newline marks to actual newlines, and strip leading BOM if present
                t = NL.transformString(t.lstrip(BOM))
                result = self.parseString(t, parseAll=parseAll)
            except ParseBaseException as pe:
                fatal = "(FATAL)" if isinstance(pe, ParseFatalException) else ""
                if '\n' in t:
                    out.append(line(pe.loc, t))
                    out.append(' ' * (col(pe.loc, t) - 1) + '^' + fatal)
                else:
                    out.append(' ' * pe.loc + '^' + fatal)
                out.append("FAIL: " + str(pe))
                success = success and failureTests
                result = pe
            except Exception as exc:
                out.append("FAIL-EXCEPTION: " + str(exc))
                success = success and failureTests
                result = exc
            else:
                success = success and not failureTests
                if postParse is not None:
                    try:
                        pp_value = postParse(t, result)
                        if pp_value is not None:
                            if isinstance(pp_value, ParseResults):
                                out.append(pp_value.dump())
                            else:
                                out.append(str(pp_value))
                        else:
                            out.append(result.dump())
                    except Exception as e:
                        out.append(result.dump(full=fullDump))
                        out.append("{0} failed: {1}: {2}".format(postParse.__name__, type(e).__name__, e))
                else:
                    out.append(result.dump(full=fullDump))

            if printResults:
                if fullDump:
                    out.append('')
                print_('\n'.join(out))

            allResults.append((t, result))

        return success, allResults


# [CPYPARSING] C-level reference to ParserElement
_ParserElement_cls = ParserElement


class _PendingSkip(ParserElement):
    # internal placeholder class to hold a place were '...' is added to a parser element,
    # once another ParserElement is added, this placeholder will be replaced with a SkipTo
    def __init__(self, expr, must_skip=False):
        super(_PendingSkip, self).__init__()
        self.strRepr = str(expr + Empty()).replace('Empty', '...')
        self.name = self.strRepr
        self.anchor = expr
        self.must_skip = must_skip

    def __add__(self, other):
        skipper = SkipTo(other).setName("...")("_skipped*")
        if self.must_skip:
            def must_skip(t):
                if not t._skipped or t._skipped.asList() == ['']:
                    del t[0]
                    t.pop("_skipped", None)
            def show_skip(t):
                if t._skipped.asList()[-1:] == ['']:
                    skipped = t.pop('_skipped')
                    t['_skipped'] = 'missing <' + repr(self.anchor) + '>'
            return (self.anchor + skipper().addParseAction(must_skip)
                    | skipper().addParseAction(show_skip)) + other

        return self.anchor + skipper + other

    def __repr__(self):
        return self.strRepr

    def parseImpl(self, *args):
        raise Exception("use of `...` expression without following SkipTo target expression")


class Token(ParserElement):
    """Abstract :class:`ParserElement` subclass, for defining atomic
    matching patterns.
    """
    def __init__(self):
        super(Token, self).__init__(savelist=False)


class Empty(Token):
    """An empty token, will always match.
    """
    def __init__(self):
        super(Empty, self).__init__()
        self.name = "Empty"
        self.mayReturnEmpty = True
        self.mayIndexError = False


class NoMatch(Token):
    """A token that will never match.
    """
    def __init__(self):
        super(NoMatch, self).__init__()
        self.name = "NoMatch"
        self.mayReturnEmpty = True
        self.mayIndexError = False
        self.errmsg = "Unmatchable token"

    def parseImpl(self, instring, loc, doActions=True):
        raise _new_ParseException(instring, loc, self.errmsg, self)


class Literal(Token):
    """Token to exactly match a specified string.

    Example::

        Literal('blah').parseString('blah')  # -> ['blah']
        Literal('blah').parseString('blahfooblah')  # -> ['blah']
        Literal('blah').parseString('bla')  # -> Exception: Expected "blah"

    For case-insensitive matching, use :class:`CaselessLiteral`.

    For keyword matching (force word break before and after the matched string),
    use :class:`Keyword` or :class:`CaselessKeyword`.
    """
    def __init__(self, matchString):
        super(Literal, self).__init__()
        self.match = matchString
        self.matchLen = len(matchString)
        try:
            self.firstMatchChar = matchString[0]
        except IndexError:
            warnings.warn("null string passed to Literal; use Empty() instead",
                            SyntaxWarning, stacklevel=2)
            _set_class(self, Empty)  # [CPYPARSING]
        self.name = '"%s"' % _ustr(self.match)
        self.errmsg = "Expected " + self.name
        self.mayReturnEmpty = False
        self.mayIndexError = False

        # Performance tuning: modify __class__ to select
        # a parseImpl optimized for single-character check
        if self.matchLen == 1 and type(self) is Literal:
            self.__class__ = _SingleCharLiteral

    # # [CPYPARSING] make safe
    # @returns_excs
    # def parseImpl(self, instring, loc, doActions=True):
    #     if instring[loc] == self.firstMatchChar and instring.startswith(self.match, loc):
    #         return loc + self.matchLen, self.match
    #     # [CPYPARSING] update furthest_loc
    #     if ParserElement._incrementalEnabled:
    #         ParserElement._furthest_locs[instring] = max(ParserElement._furthest_locs[instring], loc + self.matchLen)
    #     return ParseException(instring, loc, self.errmsg, self)
    def parseImpl(self, instring, loc, doActions=True):
        if instring[loc] == self.firstMatchChar and instring.startswith(self.match, loc):
            return loc + self.matchLen, self.match
        # [CPYPARSING] update furthest_loc
        if _ParserElement_cls._incrementalEnabled:
            ParserElement._furthest_locs[instring] = max(ParserElement._furthest_locs[instring], loc + self.matchLen)
        raise _new_ParseException(instring, loc, self.errmsg, self)

class _SingleCharLiteral(Literal):
    def parseImpl(self, instring, loc, doActions=True):
        if instring[loc] == self.firstMatchChar:
            return loc + 1, self.match
        raise _new_ParseException(instring, loc, self.errmsg, self)

_L = Literal
ParserElement._literalStringClass = Literal

class Keyword(Token):
    """Token to exactly match a specified string as a keyword, that is,
    it must be immediately followed by a non-keyword character.  Compare
    with :class:`Literal`:

     - ``Literal("if")`` will match the leading ``'if'`` in
       ``'ifAndOnlyIf'``.
     - ``Keyword("if")`` will not; it will only match the leading
       ``'if'`` in ``'if x=1'``, or ``'if(y==2)'``

    Accepts two optional constructor arguments in addition to the
    keyword string:

     - ``identChars`` is a string of characters that would be valid
       identifier characters, defaulting to all alphanumerics + "_" and
       "$"
     - ``caseless`` allows case-insensitive matching, default is ``False``.

    Example::

        Keyword("start").parseString("start")  # -> ['start']
        Keyword("start").parseString("starting")  # -> Exception

    For case-insensitive matching, use :class:`CaselessKeyword`.
    """
    DEFAULT_KEYWORD_CHARS = alphanums + "_$"

    def __init__(self, matchString, identChars=None, caseless=False):
        super(Keyword, self).__init__()
        if identChars is None:
            identChars = Keyword.DEFAULT_KEYWORD_CHARS
        self.match = matchString
        self.matchLen = len(matchString)
        try:
            self.firstMatchChar = matchString[0]
        except IndexError:
            warnings.warn("null string passed to Keyword; use Empty() instead",
                          SyntaxWarning, stacklevel=2)
        self.name = '"%s"' % self.match
        self.errmsg = "Expected " + self.name
        self.mayReturnEmpty = False
        self.mayIndexError = False
        self.caseless = caseless
        if caseless:
            self.caselessmatch = matchString.upper()
            identChars = identChars.upper()
        self.identChars = set(identChars)

    # # [CPYPARSING] make safe
    # @returns_excs
    # def parseImpl(self, instring, loc, doActions=True):
    #     if self.caseless:
    #         if ((instring[loc:loc + self.matchLen].upper() == self.caselessmatch)
    #                 and (loc >= len(instring) - self.matchLen
    #                      or instring[loc + self.matchLen].upper() not in self.identChars)
    #                 and (loc == 0
    #                      or instring[loc - 1].upper() not in self.identChars)):
    #             return loc + self.matchLen, self.match

    #     else:
    #         if instring[loc] == self.firstMatchChar:
    #             if ((self.matchLen == 1 or instring.startswith(self.match, loc))
    #                     and (loc >= len(instring) - self.matchLen
    #                          or instring[loc + self.matchLen] not in self.identChars)
    #                     and (loc == 0 or instring[loc - 1] not in self.identChars)):
    #                 return loc + self.matchLen, self.match

    #     # [CPYPARSING] update furthest_loc
    #     if ParserElement._incrementalEnabled:
    #         ParserElement._furthest_locs[instring] = max(ParserElement._furthest_locs[instring], loc + self.matchLen)
    #     return ParseException(instring, loc, self.errmsg, self)
    def parseImpl(self, instring, loc, doActions=True):
        if self.caseless:
            if ((instring[loc:loc + self.matchLen].upper() == self.caselessmatch)
                    and (loc >= len(instring) - self.matchLen
                         or instring[loc + self.matchLen].upper() not in self.identChars)
                    and (loc == 0
                         or instring[loc - 1].upper() not in self.identChars)):
                return loc + self.matchLen, self.match

        else:
            if instring[loc] == self.firstMatchChar:
                if ((self.matchLen == 1 or instring.startswith(self.match, loc))
                        and (loc >= len(instring) - self.matchLen
                             or instring[loc + self.matchLen] not in self.identChars)
                        and (loc == 0 or instring[loc - 1] not in self.identChars)):
                    return loc + self.matchLen, self.match

        # [CPYPARSING] update furthest_loc
        if _ParserElement_cls._incrementalEnabled:
            ParserElement._furthest_locs[instring] = max(ParserElement._furthest_locs[instring], loc + self.matchLen)
        raise _new_ParseException(instring, loc, self.errmsg, self)

    def copy(self):
        c = super(Keyword, self).copy()
        c.identChars = Keyword.DEFAULT_KEYWORD_CHARS
        return c

    @staticmethod
    def setDefaultKeywordChars(chars):
        """Overrides the default Keyword chars
        """
        Keyword.DEFAULT_KEYWORD_CHARS = chars

class CaselessLiteral(Literal):
    """Token to match a specified string, ignoring case of letters.
    Note: the matched results will always be in the case of the given
    match string, NOT the case of the input text.

    Example::

        OneOrMore(CaselessLiteral("CMD")).parseString("cmd CMD Cmd10") # -> ['CMD', 'CMD', 'CMD']

    (Contrast with example for :class:`CaselessKeyword`.)
    """
    def __init__(self, matchString):
        super(CaselessLiteral, self).__init__(matchString.upper())
        # Preserve the defining literal.
        self.returnString = matchString
        self.name = "'%s'" % self.returnString
        self.errmsg = "Expected " + self.name

    # # [CPYPARSING] make safe
    # @returns_excs
    # def parseImpl(self, instring, loc, doActions=True):
    #     if instring[loc:loc + self.matchLen].upper() == self.match:
    #         return loc + self.matchLen, self.returnString
    #     # [CPYPARSING] update furthest_loc
    #     if ParserElement._incrementalEnabled:
    #         ParserElement._furthest_locs[instring] = max(ParserElement._furthest_locs[instring], loc + self.matchLen)
    #     return ParseException(instring, loc, self.errmsg, self)
    def parseImpl(self, instring, loc, doActions=True):
        if instring[loc:loc + self.matchLen].upper() == self.match:
            return loc + self.matchLen, self.returnString
        # [CPYPARSING] update furthest_loc
        if _ParserElement_cls._incrementalEnabled:
            ParserElement._furthest_locs[instring] = max(ParserElement._furthest_locs[instring], loc + self.matchLen)
        raise _new_ParseException(instring, loc, self.errmsg, self)

class CaselessKeyword(Keyword):
    """
    Caseless version of :class:`Keyword`.

    Example::

        OneOrMore(CaselessKeyword("CMD")).parseString("cmd CMD Cmd10") # -> ['CMD', 'CMD']

    (Contrast with example for :class:`CaselessLiteral`.)
    """
    def __init__(self, matchString, identChars=None):
        super(CaselessKeyword, self).__init__(matchString, identChars, caseless=True)

class CloseMatch(Token):
    """A variation on :class:`Literal` which matches "close" matches,
    that is, strings with at most 'n' mismatching characters.
    :class:`CloseMatch` takes parameters:

     - ``match_string`` - string to be matched
     - ``maxMismatches`` - (``default=1``) maximum number of
       mismatches allowed to count as a match

    The results from a successful parse will contain the matched text
    from the input string and the following named results:

     - ``mismatches`` - a list of the positions within the
       match_string where mismatches were found
     - ``original`` - the original match_string used to compare
       against the input string

    If ``mismatches`` is an empty list, then the match was an exact
    match.

    Example::

        patt = CloseMatch("ATCATCGAATGGA")
        patt.parseString("ATCATCGAAXGGA") # -> (['ATCATCGAAXGGA'], {'mismatches': [[9]], 'original': ['ATCATCGAATGGA']})
        patt.parseString("ATCAXCGAAXGGA") # -> Exception: Expected 'ATCATCGAATGGA' (with up to 1 mismatches) (at char 0), (line:1, col:1)

        # exact match
        patt.parseString("ATCATCGAATGGA") # -> (['ATCATCGAATGGA'], {'mismatches': [[]], 'original': ['ATCATCGAATGGA']})

        # close match allowing up to 2 mismatches
        patt = CloseMatch("ATCATCGAATGGA", maxMismatches=2)
        patt.parseString("ATCAXCGAAXGGA") # -> (['ATCAXCGAAXGGA'], {'mismatches': [[4, 9]], 'original': ['ATCATCGAATGGA']})
    """
    def __init__(self, match_string, maxMismatches=1):
        super(CloseMatch, self).__init__()
        self.name = match_string
        self.match_string = match_string
        self.maxMismatches = maxMismatches
        self.errmsg = "Expected %r (with up to %d mismatches)" % (self.match_string, self.maxMismatches)
        self.mayIndexError = False
        self.mayReturnEmpty = False

    def parseImpl(self, instring, loc, doActions=True):
        start = loc
        instrlen = len(instring)
        maxloc = start + len(self.match_string)

        if maxloc <= instrlen:
            match_string = self.match_string
            match_stringloc = 0
            mismatches = []
            maxMismatches = self.maxMismatches

            for match_stringloc, s_m in enumerate(zip(instring[loc:maxloc], match_string)):
                src, mat = s_m
                if src != mat:
                    mismatches.append(match_stringloc)
                    if len(mismatches) > maxMismatches:
                        break
            else:
                loc = match_stringloc + 1
                results = ParseResults([instring[start:loc]])
                results['original'] = match_string
                results['mismatches'] = mismatches
                return loc, results

        raise _new_ParseException(instring, loc, self.errmsg, self)


# [CPYPARSING] compile regexes lazily: Word, Char, Regex, and QuotedString compile their regex the first time
#  it's needed rather than when they're built, if _regex_min_width can tell without compiling it that compiling
#  it would succeed (without warnings) and that it can't match an empty string (so that mayReturnEmpty, which
#  the elements that contain them read as soon as they're built, is False without matching it against one);
#  otherwise (as for every invalid pattern, which so still raises when the element is built), they compile it
#  when they're built, as pyparsing does. That makes building a big grammar (like Coconut's) faster, since
#  compiling regexes is a good part of the work, and parsing a short string uses only a few of them.

cdef extern from *:
    """
    /* the length of s if it's an exact str whose characters _cPyparsing_str_char can read (only on
       Python 3 CPython), or -1 */
    #if PY_MAJOR_VERSION >= 3 && CYTHON_COMPILING_IN_CPYTHON
    static CYTHON_INLINE Py_ssize_t _cPyparsing_str_len(PyObject *s) {
        if (!PyUnicode_CheckExact(s)) return -1;
      #if PY_VERSION_HEX < 0x030C0000
        if (PyUnicode_READY(s) < 0) { PyErr_Clear(); return -1; }
      #endif
        return PyUnicode_GET_LENGTH(s);
    }
    #define _cPyparsing_str_char(s, i) PyUnicode_READ_CHAR(s, i)
    #else
    #define _cPyparsing_str_len(s) ((void)(s), (Py_ssize_t)-1)
    #define _cPyparsing_str_char(s, i) ((void)(s), (void)(i), (Py_UCS4)0)
    #endif
    """
    Py_ssize_t _cPyparsing_str_len(object s)
    Py_UCS4 _cPyparsing_str_char(object s, Py_ssize_t i)

cdef enum:
    _RE_END = 0x110000  # what _RegexScanner.at gives past the end of the pattern (since it isn't a character)
    _RE_BIG = 0x100000  # widths are capped at this, which stands for unbounded
    _RE_MAX_DEPTH = 32  # how deeply groups can be nested
    # the kinds of escapes that _re_escape distinguishes
    _RE_NOT_SIMPLE = 0  # an escape that isn't in the subset that _regex_min_width accepts
    _RE_CHAR = 1  # a single character
    _RE_CATEGORY = 2  # a category of characters (\d, \w, \s, or their opposites)
    _RE_ASSERTION = 3  # a zero-width assertion (\b, \B, \A, or \Z)

# the flags that _regex_min_width accepts
_simple_regex_flags = int(re.IGNORECASE | re.MULTILINE | re.DOTALL | re.UNICODE)

cdef class _RegexScanner(object):
    """The state of _regex_min_width's scan of a pattern."""
    cdef object pattern
    cdef Py_ssize_t length
    cdef Py_ssize_t i  # how far the scan has gotten
    cdef set group_names
    cdef Py_ssize_t num_groups  # how many capturing groups the scan has found
    # which ASCII characters what was scanned last (a character class, sequence, or alternatives) can match something at
    #  (or, if it can match an empty string, could do anything other than match an empty string at), as the low and high
    #  64 bits, and, if it can match an empty string, whether whether it does could depend on something else too
    cdef unsigned long long low_first_chars
    cdef unsigned long long high_first_chars
    cdef bint opaque

    cdef inline Py_UCS4 at(self, Py_ssize_t j):
        """Get the character at j, or _RE_END past the end of the pattern."""
        if j < self.length:
            return _cPyparsing_str_char(self.pattern, j)
        return _RE_END

cdef inline bint _re_is_digit(Py_UCS4 c):
    return u"0" <= c <= u"9"

cdef inline bint _re_is_ascii_alnum(Py_UCS4 c):
    return u"0" <= c <= u"9" or u"a" <= c <= u"z" or u"A" <= c <= u"Z"

cdef inline Py_ssize_t _re_mul(Py_ssize_t a, Py_ssize_t b):
    """Multiply widths (capped at _RE_BIG)."""
    if a == 0 or b == 0:
        return 0
    if a >= _RE_BIG or b >= _RE_BIG or a > _RE_BIG // b:
        return _RE_BIG
    return min(a * b, _RE_BIG)

cdef inline void _re_add_chars(_RegexScanner s, Py_UCS4 lo, Py_UCS4 hi):
    """Add the ASCII characters from lo to hi to the first chars of s."""
    cdef long c = <long>lo
    while c <= <long>hi and c < 128:
        if c < 64:
            s.low_first_chars |= (<unsigned long long>1) << c
        else:
            s.high_first_chars |= (<unsigned long long>1) << (c - 64)
        c += 1

cdef void _re_add_category(_RegexScanner s, Py_UCS4 category):
    """Add the ASCII characters in the given category (one of the characters in dDwWsS) to the first chars of s."""
    cdef unsigned long long low, high
    if category in u"dD":
        low, high = 0x3FF000000000000, 0
    elif category in u"wW":
        low, high = 0x3FF000000000000, 0x7FFFFFE87FFFFFE
    else:
        low, high = 0x1F0003E00, 0
    if category in u"DWS":
        low, high = ~low, ~high
    s.low_first_chars |= low
    s.high_first_chars |= high

cdef bint _re_hex(_RegexScanner s, int num_digits, Py_UCS4* char):
    """Scan exactly num_digits hexadecimal digits into char (if they make a valid character)."""
    cdef Py_UCS4 c
    cdef long value = 0
    cdef int k
    if s.i + num_digits > s.length:
        return False
    for k in range(num_digits):
        c = s.at(s.i + k)
        # (Cython would do arithmetic on a Py_UCS4 with Python strs)
        if u"0" <= c <= u"9":
            value = value * 16 + (<long>c - 48)  # (ord("0") == 48)
        elif u"a" <= c <= u"f":
            value = value * 16 + (<long>c - 87)  # (ord("a") - 10 == 87)
        elif u"A" <= c <= u"F":
            value = value * 16 + (<long>c - 55)  # (ord("A") - 10 == 55)
        else:
            return False
    if value > 0x10FFFF:
        return False
    s.i += num_digits
    char[0] = <Py_UCS4>value
    return True

cdef int _re_escape(_RegexScanner s, bint in_class, Py_UCS4* char):
    """Scan the escape at s.i (a backslash), returning what kind of escape it is (and, for _RE_CHAR, its character
    in char). Escapes whose meaning or validity differs between versions of Python (\\z, \\N{...}, octal escapes,
    and backreferences, for example) are _RE_NOT_SIMPLE."""
    cdef Py_UCS4 c = s.at(s.i + 1)
    s.i += 2
    if c == _RE_END:
        return _RE_NOT_SIMPLE
    if c in u"dDwWsS":
        return _RE_CATEGORY
    if c in u"bBAZ":
        if not in_class:
            return _RE_ASSERTION
        if c != u"b":
            return _RE_NOT_SIMPLE
        char[0] = 8  # (\b is a backspace in a character class)
        return _RE_CHAR
    if c == u"a":
        char[0] = 7
    elif c == u"f":
        char[0] = 12
    elif c == u"n":
        char[0] = 10
    elif c == u"r":
        char[0] = 13
    elif c == u"t":
        char[0] = 9
    elif c == u"v":
        char[0] = 11
    elif c == u"x":
        if not _re_hex(s, 2, char):
            return _RE_NOT_SIMPLE
    elif c == u"u":
        if not _re_hex(s, 4, char):
            return _RE_NOT_SIMPLE
    elif c == u"U":
        if not _re_hex(s, 8, char):
            return _RE_NOT_SIMPLE
    elif _re_is_ascii_alnum(c):
        return _RE_NOT_SIMPLE
    else:
        char[0] = c  # (an escaped punctuation or non-ASCII character is just that character)
    return _RE_CHAR

cdef bint _re_class(_RegexScanner s):
    """Scan the character class whose [ is just before s.i."""
    cdef bint first = True
    cdef bint negated = False
    cdef int kind
    cdef Py_UCS4 c
    cdef Py_UCS4 lo = 0
    cdef Py_UCS4 hi = 0
    s.low_first_chars = s.high_first_chars = 0
    if s.at(s.i) == u"^":
        s.i += 1
        negated = True
    while True:
        c = s.at(s.i)
        if c == _RE_END:
            return False
        if c == u"]" and not first:
            s.i += 1
            if negated:
                s.low_first_chars = ~s.low_first_chars
                s.high_first_chars = ~s.high_first_chars
            return True
        # (a [ in a character class could be a nested set, and so could a doubled -, &, ~, or |, which newer
        #  versions of Python warn about)
        if c == u"[" or c in u"-&~|" and s.at(s.i + 1) == c:
            return False
        if c == u"\\":
            kind = _re_escape(s, True, &lo)
            if kind == _RE_NOT_SIMPLE:
                return False
        else:
            # (a - anywhere but at the start or the end of the class would be part of a range)
            if c == u"-" and not first and s.at(s.i + 1) != u"]":
                return False
            s.i += 1
            kind = _RE_CHAR
            lo = c
        first = False
        if s.at(s.i) == u"-" and s.at(s.i + 1) != u"]":
            # a range
            s.i += 1
            c = s.at(s.i)
            if kind != _RE_CHAR or c == _RE_END or c in u"-[]&~|":
                return False
            if c == u"\\":
                if _re_escape(s, True, &hi) != _RE_CHAR:
                    return False
            else:
                s.i += 1
                hi = c
            if hi < lo:
                return False
            _re_add_chars(s, lo, hi)
        elif kind == _RE_CHAR:
            _re_add_chars(s, lo, lo)
        else:
            _re_add_category(s, s.at(s.i - 1))

cdef int _re_quantifier(_RegexScanner s, Py_ssize_t* q_min, Py_ssize_t* q_max):
    """Scan the quantifier at s.i if there is one, returning 1 if there is (with its bounds in q_min and q_max), 0 if
    there isn't, or -1 if it's not in the subset that _regex_min_width accepts."""
    cdef Py_UCS4 c = s.at(s.i)
    cdef Py_ssize_t j, lo, hi, lo_digits, hi_digits
    if c == u"*":
        s.i += 1
        q_min[0] = 0
        q_max[0] = _RE_BIG
    elif c == u"+":
        s.i += 1
        q_min[0] = 1
        q_max[0] = _RE_BIG
    elif c == u"?":
        s.i += 1
        q_min[0] = 0
        q_max[0] = 1
    elif c == u"{":
        # (only {m}, {m,}, {,n}, and {m,n}, with up to four digits each, rather than braces that are literals)
        j = s.i + 1
        lo = 0
        lo_digits = 0
        while _re_is_digit(s.at(j)):
            lo = lo * 10 + (<long>s.at(j) - 48)  # (ord("0") == 48)
            lo_digits += 1
            j += 1
        if s.at(j) == u",":
            j += 1
            hi = 0
            hi_digits = 0
            while _re_is_digit(s.at(j)):
                hi = hi * 10 + (<long>s.at(j) - 48)
                hi_digits += 1
                j += 1
            if not hi_digits:
                if not lo_digits:
                    return -1
                hi = _RE_BIG
        else:
            hi = lo
            hi_digits = lo_digits
            if not lo_digits:
                return -1
        if s.at(j) != u"}" or lo_digits > 4 or hi_digits > 4 or hi < lo:
            return -1
        s.i = j + 1
        q_min[0] = lo
        q_max[0] = hi
    else:
        return 0
    if s.at(s.i) == u"?":
        s.i += 1
    # (a quantifier of a quantifier is an error, except for possessive quantifiers on Python 3.11 and later)
    if s.at(s.i) in u"*+?{":
        return -1
    return 1

cdef bint _re_alternatives(_RegexScanner s, int depth, Py_ssize_t* lo, Py_ssize_t* hi):
    """Scan the alternatives (separated by |) at s.i, up to a ) or the end of the pattern, getting the minimum and
    maximum widths of what they can match."""
    cdef Py_ssize_t alt_lo, alt_hi
    cdef bint first = True
    cdef unsigned long long low = 0
    cdef unsigned long long high = 0
    cdef bint opaque = False
    if depth > _RE_MAX_DEPTH:
        return False
    while True:
        if not _re_sequence(s, depth, &alt_lo, &alt_hi):
            return False
        if first or alt_lo < lo[0]:
            lo[0] = alt_lo
        if first or alt_hi > hi[0]:
            hi[0] = alt_hi
        first = False
        low |= s.low_first_chars
        high |= s.high_first_chars
        opaque |= s.opaque
        if s.at(s.i) != u"|":
            s.low_first_chars = low
            s.high_first_chars = high
            s.opaque = opaque
            return True
        s.i += 1

cdef bint _re_sequence(_RegexScanner s, int depth, Py_ssize_t* lo, Py_ssize_t* hi):
    """Scan the sequence of items at s.i, up to a |, a ), or the end of the pattern, getting the minimum and maximum
    widths of what it can match."""
    cdef Py_UCS4 c
    cdef Py_UCS4 char = 0
    cdef Py_ssize_t item_lo, item_hi, q_min, q_max, name_start
    cdef bint repeatable
    cdef int look, kind, quantified
    cdef unsigned long long low = 0
    cdef unsigned long long high = 0
    cdef unsigned long long low_not_ahead = 0
    cdef unsigned long long high_not_ahead = 0
    cdef bint opaque = False
    cdef bint negated = False
    lo[0] = hi[0] = 0
    while True:
        c = s.at(s.i)
        if c == _RE_END or c == u"|" or c == u")":
            # (what negative lookaheads at the start look for only matters if nothing has to match after them)
            s.low_first_chars = low if lo[0] else low | low_not_ahead
            s.high_first_chars = high if lo[0] else high | high_not_ahead
            s.opaque = opaque and not lo[0]
            return True
        repeatable = True
        if c == u"(":
            s.i += 1
            look = 0  # (1 for a lookahead, 2 for a lookbehind)
            if s.at(s.i) != u"?":
                s.num_groups += 1
            else:
                c = s.at(s.i + 1)
                if c == u":":
                    s.i += 2
                elif c == u"=" or c == u"!":
                    s.i += 2
                    look = 1
                    negated = c == u"!"
                elif c == u"<" and (s.at(s.i + 2) == u"=" or s.at(s.i + 2) == u"!"):
                    s.i += 3
                    look = 2
                elif c == u"P" and s.at(s.i + 2) == u"<":
                    # a named group (with an ASCII identifier as its name)
                    s.i += 3
                    name_start = s.i
                    c = s.at(s.i)
                    if not (c == u"_" or _re_is_ascii_alnum(c) and not _re_is_digit(c)):
                        return False
                    while True:
                        c = s.at(s.i)
                        if not (c == u"_" or _re_is_ascii_alnum(c)):
                            break
                        s.i += 1
                    if c != u">":
                        return False
                    name = s.pattern[name_start:s.i]
                    if name in s.group_names:
                        return False
                    s.group_names.add(name)
                    s.num_groups += 1
                    s.i += 1
                else:
                    # (inline flags, comments, named backreferences, conditionals, atomic groups, etc.)
                    return False
            # (Python 3.4 and older only support 99 capturing groups)
            if s.num_groups > 99:
                return False
            if not _re_alternatives(s, depth + 1, &item_lo, &item_hi) or s.at(s.i) != u")":
                return False
            s.i += 1
            if look:
                # (lookbehinds must have a fixed width)
                if look == 2 and (item_lo != item_hi or item_hi > 1000):
                    return False
                if look == 1 and negated and item_lo:
                    if not lo[0]:
                        low_not_ahead |= s.low_first_chars
                        high_not_ahead |= s.high_first_chars
                else:
                    opaque = True
                s.low_first_chars = s.high_first_chars = 0
                item_lo = item_hi = 0
                repeatable = False
            opaque |= s.opaque and not item_lo
        elif c == u"[":
            s.i += 1
            if not _re_class(s):
                return False
            item_lo = item_hi = 1
        elif c == u".":
            s.i += 1
            item_lo = item_hi = 1
            s.low_first_chars = s.high_first_chars = ~(<unsigned long long>0)
        elif c == u"^" or c == u"$":
            s.i += 1
            item_lo = item_hi = 0
            repeatable = False
            opaque = True
            s.low_first_chars = s.high_first_chars = 0
        elif c == u"\\":
            kind = _re_escape(s, False, &char)
            if kind == _RE_NOT_SIMPLE:
                return False
            s.low_first_chars = s.high_first_chars = 0
            if kind == _RE_ASSERTION:
                item_lo = item_hi = 0
                repeatable = False
                opaque = True
            else:
                item_lo = item_hi = 1
                if kind == _RE_CHAR:
                    _re_add_chars(s, char, char)
                else:
                    _re_add_category(s, s.at(s.i - 1))
        elif c in u"*+?{":
            # (nothing to repeat, or a literal brace)
            return False
        else:
            s.i += 1
            item_lo = item_hi = 1
            s.low_first_chars = s.high_first_chars = 0
            _re_add_chars(s, c, c)
        if not lo[0]:
            low |= s.low_first_chars
            high |= s.high_first_chars
        quantified = _re_quantifier(s, &q_min, &q_max)
        if quantified < 0:
            return False
        if quantified:
            # (only repeating what has to match at least one character, since some versions of Python don't allow
            #  repeating what could match an empty string)
            if not repeatable or item_lo < 1:
                return False
            item_lo = _re_mul(item_lo, q_min)
            item_hi = _re_mul(item_hi, q_max)
        lo[0] = min(lo[0] + item_lo, _RE_BIG)
        hi[0] = min(hi[0] + item_hi, _RE_BIG)

cdef _RegexScanner _scan_regex(pattern, flags, Py_ssize_t* lo):
    """Scan the given regex, getting the minimum width of what it can match, or return None if it's not in the subset that
    _regex_min_width accepts."""
    cdef _RegexScanner s
    cdef Py_ssize_t hi = 0
    cdef Py_ssize_t length = _cPyparsing_str_len(pattern)
    if length < 0:
        return None
    if not isinstance(flags, int) or flags | _simple_regex_flags != _simple_regex_flags:
        return None
    s = _RegexScanner.__new__(_RegexScanner)
    s.pattern = pattern
    s.length = length
    s.i = 0
    s.group_names = set()
    s.num_groups = 0
    s.opaque = False
    if not _re_alternatives(s, 0, lo, &hi) or s.i != length:
        return None
    return s

cdef Py_ssize_t _regex_min_width(pattern, flags) except -2:
    """Get the minimum width of what the given regex can match (as re would compute it), if we can tell without
    compiling it that compiling it would succeed, without any warnings, on every version of Python (by checking that
    it's an exact str that only uses a simple subset of regex syntax and flags), or else -1 (always on Python 2, and
    on implementations other than CPython)."""
    cdef Py_ssize_t lo = 0
    if _scan_regex(pattern, flags, &lo) is None:
        return -1
    return lo

def _simple_regex_min_width(pattern, flags=0):
    """Python-level access to _regex_min_width, for testing."""
    return _regex_min_width(pattern, flags)

cdef object _get_chars(unsigned long long low, unsigned long long high):
    """Get a string of the ASCII characters whose bits are set in low and high."""
    return u"".join([chr(c) for c in range(128) if ((low >> c) if c < 64 else (high >> (c - 64))) & 1])

def _simple_regex_first_chars(pattern, flags=0):
    """Python-level access to what _scan_regex finds out about what a regex can start with, for testing: a string of the
    ASCII characters, and whether it always matches an empty string at any other ASCII character (rather than never
    matching there), or None if it can't tell."""
    cdef Py_ssize_t lo = 0
    cdef _RegexScanner s = _scan_regex(pattern, flags, &lo)
    if s is None or s.opaque or flags & re.IGNORECASE:
        return None
    return _get_chars(s.low_first_chars, s.high_first_chars), not lo

cdef class _LazyRegexAttr(object):
    """Descriptor for the re or re_match attribute of an element whose regex is compiled lazily (see
    _regex_min_width): the first time either attribute is needed, it compiles the regex (with the element's
    _compile_lazy_regex method) and sets the attribute on the element, where it's found from then on (since this is
    a non-data descriptor). An element copied or pickled before its regex is compiled compiles it when it's first
    needed, too. Threads may compile an element's regex at the same time, which is harmless: each attribute is set
    with dict.setdefault (which is atomic, also on free-threaded builds), re before re_match, so they all end up
    using the same compiled regex (re's cache can give them different but equivalent ones), and re_match is always
    the match method of re."""
    cdef bint is_re_match

    def __init__(self, is_re_match):
        self.is_re_match = is_re_match

    def __get__(self, elem, elem_type):
        if elem is None:
            return self
        elem_dict = elem.__dict__
        try:
            compiled = elem_dict["re"]
        except KeyError:
            compiled = elem_dict.setdefault("re", elem._compile_lazy_regex())
        if not self.is_re_match:
            return compiled
        return elem_dict.setdefault("re_match", compiled.match)

cdef object _compile_if_lazy(elem):
    """Compile the regex of elem now if it's compiled lazily and hasn't been compiled yet."""
    if isinstance(getattr(type(elem), "re_match", None), _LazyRegexAttr):
        elem.re_match
        elem.re


class Word(Token):
    """Token for matching words composed of allowed character sets.
    Defined with string containing all allowed initial characters, an
    optional string containing allowed body characters (if omitted,
    defaults to the initial character set), and an optional minimum,
    maximum, and/or exact length.  The default value for ``min`` is
    1 (a minimum value < 1 is not valid); the default values for
    ``max`` and ``exact`` are 0, meaning no maximum or exact
    length restriction. An optional ``excludeChars`` parameter can
    list characters that might be found in the input ``bodyChars``
    string; useful to define a word of all printables except for one or
    two characters, for instance.

    :class:`srange` is useful for defining custom character set strings
    for defining ``Word`` expressions, using range notation from
    regular expression character sets.

    A common mistake is to use :class:`Word` to match a specific literal
    string, as in ``Word("Address")``. Remember that :class:`Word`
    uses the string argument to define *sets* of matchable characters.
    This expression would match "Add", "AAA", "dAred", or any other word
    made up of the characters 'A', 'd', 'r', 'e', and 's'. To match an
    exact literal string, use :class:`Literal` or :class:`Keyword`.

    pyparsing includes helper strings for building Words:

     - :class:`alphas`
     - :class:`nums`
     - :class:`alphanums`
     - :class:`hexnums`
     - :class:`alphas8bit` (alphabetic characters in ASCII range 128-255
       - accented, tilded, umlauted, etc.)
     - :class:`punc8bit` (non-alphabetic characters in ASCII range
       128-255 - currency, symbols, superscripts, diacriticals, etc.)
     - :class:`printables` (any non-whitespace character)

    Example::

        # a word composed of digits
        integer = Word(nums) # equivalent to Word("0123456789") or Word(srange("0-9"))

        # a word with a leading capital, and zero or more lowercase
        capital_word = Word(alphas.upper(), alphas.lower())

        # hostnames are alphanumeric, with leading alpha, and '-'
        hostname = Word(alphas, alphanums + '-')

        # roman numeral (not a strict parser, accepts invalid mix of characters)
        roman = Word("IVXLCDM")

        # any string of non-whitespace characters, except for ','
        csv_value = Word(printables, excludeChars=",")
    """
    def __init__(self, initChars, bodyChars=None, min=1, max=0, exact=0, asKeyword=False, excludeChars=None):
        super(Word, self).__init__()
        if excludeChars:
            excludeChars = set(excludeChars)
            initChars = ''.join(c for c in initChars if c not in excludeChars)
            if bodyChars:
                bodyChars = ''.join(c for c in bodyChars if c not in excludeChars)
        self.initCharsOrig = initChars
        self.initChars = set(initChars)
        if bodyChars:
            self.bodyCharsOrig = bodyChars
            self.bodyChars = set(bodyChars)
        else:
            self.bodyCharsOrig = initChars
            self.bodyChars = set(initChars)

        self.maxSpecified = max > 0

        if min < 1:
            raise ValueError("cannot specify a minimum length < 1; use Optional(Word()) if zero-length word is permitted")

        self.minLen = min

        if max > 0:
            self.maxLen = max
        else:
            self.maxLen = _MAX_INT

        if exact > 0:
            self.maxLen = exact
            self.minLen = exact

        self.name = _ustr(self)
        self.errmsg = "Expected " + self.name
        self.mayIndexError = False
        self.asKeyword = asKeyword

        if ' ' not in self.initCharsOrig + self.bodyCharsOrig and (min == 1 and max == 0 and exact == 0):
            if self.bodyCharsOrig == self.initCharsOrig:
                self.reString = "[%s]+" % _escapeRegexRangeChars(self.initCharsOrig)
            elif len(self.initCharsOrig) == 1:
                self.reString = "%s[%s]*" % (re.escape(self.initCharsOrig),
                                             _escapeRegexRangeChars(self.bodyCharsOrig),)
            else:
                self.reString = "[%s][%s]*" % (_escapeRegexRangeChars(self.initCharsOrig),
                                               _escapeRegexRangeChars(self.bodyCharsOrig),)
            if self.asKeyword:
                self.reString = r"\b" + self.reString + r"\b"

            # [CPYPARSING] compile the regex lazily if we can (see _regex_min_width)
            if _regex_min_width(self.reString, 0) > 0:
                # (so that _WordRegex's _LazyRegexAttr gets it)
                del self.re
                _set_class(self, _WordRegex)
            else:
                try:
                    self.re = re.compile(self.reString)
                except Exception:
                    self.re = None
                else:
                    self.re_match = self.re.match
                    _set_class(self, _WordRegex)  # [CPYPARSING]

    # # [CPYPARSING] make safe
    # @returns_excs
    # def parseImpl(self, instring, loc, doActions=True):
    #     if instring[loc] not in self.initChars:
    #         return ParseException(instring, loc, self.errmsg, self)

    #     start = loc
    #     loc += 1
    #     instrlen = len(instring)
    #     bodychars = self.bodyChars
    #     maxloc = start + self.maxLen
    #     maxloc = min(maxloc, instrlen)
    #     while loc < maxloc and instring[loc] in bodychars:
    #         loc += 1

    #     throwException = False
    #     if loc - start < self.minLen:
    #         throwException = True
    #     elif self.maxSpecified and loc < instrlen and instring[loc] in bodychars:
    #         throwException = True
    #     elif self.asKeyword:
    #         if (start > 0 and instring[start - 1] in bodychars
    #                 or loc < instrlen and instring[loc] in bodychars):
    #             throwException = True

    #     if throwException:
    #         return ParseException(instring, loc, self.errmsg, self)

    #     return loc, instring[start:loc]
    def parseImpl(self, instring, loc, doActions=True):
        if instring[loc] not in self.initChars:
            raise _new_ParseException(instring, loc, self.errmsg, self)

        start = loc
        loc += 1
        instrlen = len(instring)
        bodychars = self.bodyChars
        maxloc = start + self.maxLen
        maxloc = min(maxloc, instrlen)
        while loc < maxloc and instring[loc] in bodychars:
            loc += 1

        throwException = False
        if loc - start < self.minLen:
            throwException = True
        elif self.maxSpecified and loc < instrlen and instring[loc] in bodychars:
            throwException = True
        elif self.asKeyword:
            if (start > 0 and instring[start - 1] in bodychars
                    or loc < instrlen and instring[loc] in bodychars):
                throwException = True

        if throwException:
            raise _new_ParseException(instring, loc, self.errmsg, self)

        return loc, instring[start:loc]

    def __str__(self):
        try:
            return super(Word, self).__str__()
        except Exception:
            pass

        if self.strRepr is None:

            def charsAsStr(s):
                if len(s) > 4:
                    return s[:4] + "..."
                else:
                    return s

            if self.initCharsOrig != self.bodyCharsOrig:
                self.strRepr = "W:(%s, %s)" % (charsAsStr(self.initCharsOrig), charsAsStr(self.bodyCharsOrig))
            else:
                self.strRepr = "W:(%s)" % charsAsStr(self.initCharsOrig)

        return self.strRepr

class _WordRegex(Word):
    # # [CPYPARSING] make safe
    # @returns_excs
    # def parseImpl(self, instring, loc, doActions=True):
    #     result = self.re_match(instring, loc)
    #     if not result:
    #         # [CPYPARSING] update furthest_loc
    #         self._update_furthest_loc_for_regex(instring, loc)
    #         return ParseException(instring, loc, self.errmsg, self)

    #     loc = result.end()
    #     # [CPYPARSING] update furthest_loc
    #     self._update_furthest_loc_for_regex(instring, loc)
    #     return loc, result.group()
    def parseImpl(self, instring, loc, doActions=True):
        result = self.re_match(instring, loc)
        if not result:
            # [CPYPARSING] update furthest_loc
            self._update_furthest_loc_for_regex(instring, loc)
            raise _new_ParseException(instring, loc, self.errmsg, self)

        loc = result.end()
        # [CPYPARSING] update furthest_loc
        self._update_furthest_loc_for_regex(instring, loc)
        return loc, result.group()

    # [CPYPARSING] compile the regex lazily (see _LazyRegexAttr)
    def _compile_lazy_regex(self):
        return re.compile(self.reString)


class Char(_WordRegex):
    """A short-cut class for defining ``Word(characters, exact=1)``,
    when defining a match of any single character in a string of
    characters.
    """
    def __init__(self, charset, asKeyword=False, excludeChars=None):
        super(Char, self).__init__(charset, exact=1, asKeyword=asKeyword, excludeChars=excludeChars)
        self.reString = "[%s]" % _escapeRegexRangeChars(''.join(self.initChars))
        if asKeyword:
            self.reString = r"\b%s\b" % self.reString
        # [CPYPARSING] compile the regex lazily if we can (see _regex_min_width)
        if _regex_min_width(self.reString, 0) > 0:
            # (so that _WordRegex's _LazyRegexAttr gets it)
            del self.re
        else:
            self.re = re.compile(self.reString)
            self.re_match = self.re.match


class Regex(Token):
    r"""Token for matching strings that match a given regular
    expression. Defined with string specifying the regular expression in
    a form recognized by the stdlib Python  `re module <https://docs.python.org/3/library/re.html>`_.
    If the given regex contains named groups (defined using ``(?P<name>...)``),
    these will be preserved as named parse results.

    If instead of the Python stdlib re module you wish to use a different RE module
    (such as the `regex` module), you can replace it by either building your
    Regex object with a compiled RE that was compiled using regex:

    Example::

        realnum = Regex(r"[+-]?\d+\.\d*")
        date = Regex(r'(?P<year>\d{4})-(?P<month>\d\d?)-(?P<day>\d\d?)')
        # ref: https://stackoverflow.com/questions/267399/how-do-you-match-only-valid-roman-numerals-with-a-regular-expression
        roman = Regex(r"M{0,4}(CM|CD|D?{0,3})(XC|XL|L?X{0,3})(IX|IV|V?I{0,3})")

        # use regex module instead of stdlib re module to construct a Regex using
        # a compiled regular expression
        import regex
        parser = pp.Regex(regex.compile(r'[0-9]'))

    """
    def __init__(self, pattern, flags=0, asGroupList=False, asMatch=False):
        """The parameters ``pattern`` and ``flags`` are passed
        to the ``re.compile()`` function as-is. See the Python
        `re module <https://docs.python.org/3/library/re.html>`_ module for an
        explanation of the acceptable patterns and flags.
        """
        super(Regex, self).__init__()

        if isinstance(pattern, basestring):
            if not pattern:
                warnings.warn("null string passed to Regex; use Empty() instead",
                              SyntaxWarning, stacklevel=2)

            self.pattern = pattern
            self.flags = flags

            # [CPYPARSING] compile the regex lazily if we can (see _regex_min_width)
            lazy = _regex_min_width(pattern, flags) > 0
            if lazy:
                self.reString = self.pattern
            else:
                try:
                    self.re = re.compile(self.pattern, self.flags)
                    self.reString = self.pattern
                except sre_constants.error:
                    warnings.warn("invalid pattern (%s) passed to Regex" % pattern,
                                  SyntaxWarning, stacklevel=2)
                    raise

        elif hasattr(pattern, 'pattern') and hasattr(pattern, 'match'):
            lazy = False
            self.re = pattern
            self.pattern = self.reString = pattern.pattern
            self.flags = flags

        else:
            raise TypeError("Regex may only be constructed with a string or a compiled RE object")

        if lazy:
            # (so that Regex's _LazyRegexAttr gets it)
            del self.re
        else:
            self.re_match = self.re.match

        self.name = _ustr(self)
        self.errmsg = "Expected " + self.name
        self.mayIndexError = False
        # [CPYPARSING] a lazily compiled regex can't match an empty string (see _regex_min_width)
        self.mayReturnEmpty = not lazy and self.re_match("") is not None
        self.asGroupList = asGroupList
        self.asMatch = asMatch
        if self.asGroupList:
            self.parseImpl = self.parseImplAsGroupList
        if self.asMatch:
            self.parseImpl = self.parseImplAsMatch

    # # [CPYPARSING] make safe
    # @returns_excs
    # def parseImpl(self, instring, loc, doActions=True):
    #     result = self.re_match(instring, loc)
    #     if not result:
    #         # [CPYPARSING] update furthest_loc
    #         self._update_furthest_loc_for_regex(instring, loc, self.flags)
    #         return ParseException(instring, loc, self.errmsg, self)

    #     loc = result.end()
    #     ret = ParseResults(result.group())
    #     d = result.groupdict()
    #     if d:
    #         for k, v in d.items():
    #             ret[k] = v
    #     # [CPYPARSING] update furthest_loc
    #     self._update_furthest_loc_for_regex(instring, loc, self.flags)
    #     return loc, ret
    def parseImpl(self, instring, loc, doActions=True):
        result = self.re_match(instring, loc)
        if not result:
            # [CPYPARSING] update furthest_loc
            self._update_furthest_loc_for_regex(instring, loc, self.flags)
            raise _new_ParseException(instring, loc, self.errmsg, self)

        loc = result.end()
        ret = ParseResults(result.group())
        d = result.groupdict()
        if d:
            for k, v in d.items():
                ret[k] = v
        # [CPYPARSING] update furthest_loc
        self._update_furthest_loc_for_regex(instring, loc, self.flags)
        return loc, ret

    # # [CPYPARSING] make safe
    # @returns_excs
    # def parseImplAsGroupList(self, instring, loc, doActions=True):
    #     result = self.re_match(instring, loc)
    #     if not result:
    #         # [CPYPARSING] update furthest_loc
    #         self._update_furthest_loc_for_regex(instring, loc, self.flags)
    #         return ParseException(instring, loc, self.errmsg, self)

    #     loc = result.end()
    #     ret = result.groups()
    #     # [CPYPARSING] update furthest_loc
    #     self._update_furthest_loc_for_regex(instring, loc, self.flags)
    #     return loc, ret
    def parseImplAsGroupList(self, instring, loc, doActions=True):
        result = self.re_match(instring, loc)
        if not result:
            # [CPYPARSING] update furthest_loc
            self._update_furthest_loc_for_regex(instring, loc, self.flags)
            raise _new_ParseException(instring, loc, self.errmsg, self)

        loc = result.end()
        ret = result.groups()
        # [CPYPARSING] update furthest_loc
        self._update_furthest_loc_for_regex(instring, loc, self.flags)
        return loc, ret

    # # [CPYPARSING] make safe
    # @returns_excs
    # def parseImplAsMatch(self, instring, loc, doActions=True):
    #     result = self.re_match(instring, loc)
    #     if not result:
    #         # [CPYPARSING] update furthest_loc
    #         self._update_furthest_loc_for_regex(instring, loc, self.flags)
    #         return ParseException(instring, loc, self.errmsg, self)

    #     loc = result.end()
    #     ret = result
    #     # [CPYPARSING] update furthest_loc
    #     self._update_furthest_loc_for_regex(instring, loc, self.flags)
    #     return loc, ret
    def parseImplAsMatch(self, instring, loc, doActions=True):
        result = self.re_match(instring, loc)
        if not result:
            # [CPYPARSING] update furthest_loc
            self._update_furthest_loc_for_regex(instring, loc, self.flags)
            raise _new_ParseException(instring, loc, self.errmsg, self)

        loc = result.end()
        ret = result
        # [CPYPARSING] update furthest_loc
        self._update_furthest_loc_for_regex(instring, loc, self.flags)
        return loc, ret

    def __str__(self):
        try:
            return super(Regex, self).__str__()
        except Exception:
            pass

        if self.strRepr is None:
            self.strRepr = "Re:(%s)" % repr(self.pattern)

        return self.strRepr

    def sub(self, repl):
        r"""
        Return Regex with an attached parse action to transform the parsed
        result as if called using `re.sub(expr, repl, string) <https://docs.python.org/3/library/re.html#re.sub>`_.

        Example::

            make_html = Regex(r"(\w+):(.*?):").sub(r"<\1>\2</\1>")
            print(make_html.transformString("h1:main title:"))
            # prints "<h1>main title</h1>"
        """
        if self.asGroupList:
            warnings.warn("cannot use sub() with Regex(asGroupList=True)",
                          SyntaxWarning, stacklevel=2)
            raise SyntaxError()

        if self.asMatch and callable(repl):
            warnings.warn("cannot use sub() with a callable with Regex(asMatch=True)",
                          SyntaxWarning, stacklevel=2)
            raise SyntaxError()

        if self.asMatch:
            def pa(tokens):
                return tokens[0].expand(repl)
        else:
            def pa(tokens):
                return self.re.sub(repl, tokens[0])
        return self.addParseAction(pa)

    # [CPYPARSING] compile the regex lazily (see _LazyRegexAttr)
    def _compile_lazy_regex(self):
        try:
            return re.compile(self.pattern, self.flags)
        except sre_constants.error:
            warnings.warn("invalid pattern (%s) passed to Regex" % self.pattern,
                          SyntaxWarning, stacklevel=2)
            raise

class QuotedString(Token):
    r"""
    Token for matching strings that are delimited by quoting characters.

    Defined with the following parameters:

        - quoteChar - string of one or more characters defining the
          quote delimiting string
        - escChar - character to escape quotes, typically backslash
          (default= ``None``)
        - escQuote - special quote sequence to escape an embedded quote
          string (such as SQL's ``""`` to escape an embedded ``"``)
          (default= ``None``)
        - multiline - boolean indicating whether quotes can span
          multiple lines (default= ``False``)
        - unquoteResults - boolean indicating whether the matched text
          should be unquoted (default= ``True``)
        - endQuoteChar - string of one or more characters defining the
          end of the quote delimited string (default= ``None``  => same as
          quoteChar)
        - convertWhitespaceEscapes - convert escaped whitespace
          (``'\t'``, ``'\n'``, etc.) to actual whitespace
          (default= ``True``)

    Example::

        qs = QuotedString('"')
        print(qs.searchString('lsjdf "This is the quote" sldjf'))
        complex_qs = QuotedString('{{', endQuoteChar='}}')
        print(complex_qs.searchString('lsjdf {{This is the "quote"}} sldjf'))
        sql_qs = QuotedString('"', escQuote='""')
        print(sql_qs.searchString('lsjdf "This is the quote with ""embedded"" quotes" sldjf'))

    prints::

        [['This is the quote']]
        [['This is the "quote"']]
        [['This is the quote with "embedded" quotes']]
    """
    def __init__(self, quoteChar, escChar=None, escQuote=None, multiline=False,
                 unquoteResults=True, endQuoteChar=None, convertWhitespaceEscapes=True):
        super(QuotedString, self).__init__()

        # remove white space from quote chars - wont work anyway
        quoteChar = quoteChar.strip()
        if not quoteChar:
            warnings.warn("quoteChar cannot be the empty string", SyntaxWarning, stacklevel=2)
            raise SyntaxError()

        if endQuoteChar is None:
            endQuoteChar = quoteChar
        else:
            endQuoteChar = endQuoteChar.strip()
            if not endQuoteChar:
                warnings.warn("endQuoteChar cannot be the empty string", SyntaxWarning, stacklevel=2)
                raise SyntaxError()

        self.quoteChar = quoteChar
        self.quoteCharLen = len(quoteChar)
        self.firstQuoteChar = quoteChar[0]
        self.endQuoteChar = endQuoteChar
        self.endQuoteCharLen = len(endQuoteChar)
        self.escChar = escChar
        self.escQuote = escQuote
        self.unquoteResults = unquoteResults
        self.convertWhitespaceEscapes = convertWhitespaceEscapes

        if multiline:
            self.flags = re.MULTILINE | re.DOTALL
            self.pattern = r'%s(?:[^%s%s]' % (re.escape(self.quoteChar),
                                              _escapeRegexRangeChars(self.endQuoteChar[0]),
                                              (escChar is not None and _escapeRegexRangeChars(escChar) or ''))
        else:
            self.flags = 0
            self.pattern = r'%s(?:[^%s\n\r%s]' % (re.escape(self.quoteChar),
                                                  _escapeRegexRangeChars(self.endQuoteChar[0]),
                                                  (escChar is not None and _escapeRegexRangeChars(escChar) or ''))
        if len(self.endQuoteChar) > 1:
            self.pattern += (
                '|(?:' + ')|(?:'.join("%s[^%s]" % (re.escape(self.endQuoteChar[:i]),
                                                   _escapeRegexRangeChars(self.endQuoteChar[i]))
                                      for i in range(len(self.endQuoteChar) - 1, 0, -1)) + ')')

        if escQuote:
            self.pattern += (r'|(?:%s)' % re.escape(escQuote))
        if escChar:
            self.pattern += (r'|(?:%s.)' % re.escape(escChar))
            self.escCharReplacePattern = re.escape(self.escChar) + "(.)"
        self.pattern += (r')*%s' % re.escape(self.endQuoteChar))

        # [CPYPARSING] compile the regex lazily if we can (see _regex_min_width)
        if _regex_min_width(self.pattern, self.flags) > 0:
            # (so that QuotedString's _LazyRegexAttr gets it)
            del self.re
            self.reString = self.pattern
        else:
            try:
                self.re = re.compile(self.pattern, self.flags)
                self.reString = self.pattern
                self.re_match = self.re.match
            except sre_constants.error:
                warnings.warn("invalid pattern (%s) passed to Regex" % self.pattern,
                              SyntaxWarning, stacklevel=2)
                raise

        self.name = _ustr(self)
        self.errmsg = "Expected " + self.name
        self.mayIndexError = False
        self.mayReturnEmpty = True

    # # [CPYPARSING] make safe
    # @returns_excs
    # def parseImpl(self, instring, loc, doActions=True):
    #     result = instring[loc] == self.firstQuoteChar and self.re_match(instring, loc) or None
    #     if not result:
    #         # [CPYPARSING] update furthest_loc
    #         self._update_furthest_loc_for_regex(instring, loc, self.flags)
    #         return ParseException(instring, loc, self.errmsg, self)

    #     loc = result.end()
    #     ret = result.group()

    #     if self.unquoteResults:

    #         # strip off quotes
    #         ret = ret[self.quoteCharLen: -self.endQuoteCharLen]

    #         if isinstance(ret, basestring):
    #             # replace escaped whitespace
    #             if '\\' in ret and self.convertWhitespaceEscapes:
    #                 ws_map = {
    #                     r'\t': '\t',
    #                     r'\n': '\n',
    #                     r'\f': '\f',
    #                     r'\r': '\r',
    #                 }
    #                 for wslit, wschar in ws_map.items():
    #                     ret = ret.replace(wslit, wschar)

    #             # replace escaped characters
    #             if self.escChar:
    #                 ret = re.sub(self.escCharReplacePattern, r"\g<1>", ret)

    #             # replace escaped quotes
    #             if self.escQuote:
    #                 ret = ret.replace(self.escQuote, self.endQuoteChar)

    #     # [CPYPARSING] update furthest_loc
    #     self._update_furthest_loc_for_regex(instring, loc, self.flags)
    #     return loc, ret
    def parseImpl(self, instring, loc, doActions=True):
        result = instring[loc] == self.firstQuoteChar and self.re_match(instring, loc) or None
        if not result:
            # [CPYPARSING] update furthest_loc
            self._update_furthest_loc_for_regex(instring, loc, self.flags)
            raise _new_ParseException(instring, loc, self.errmsg, self)

        loc = result.end()
        ret = result.group()

        if self.unquoteResults:

            # strip off quotes
            ret = ret[self.quoteCharLen: -self.endQuoteCharLen]

            if isinstance(ret, basestring):
                # replace escaped whitespace
                if '\\' in ret and self.convertWhitespaceEscapes:
                    ws_map = {
                        r'\t': '\t',
                        r'\n': '\n',
                        r'\f': '\f',
                        r'\r': '\r',
                    }
                    for wslit, wschar in ws_map.items():
                        ret = ret.replace(wslit, wschar)

                # replace escaped characters
                if self.escChar:
                    ret = re.sub(self.escCharReplacePattern, r"\g<1>", ret)

                # replace escaped quotes
                if self.escQuote:
                    ret = ret.replace(self.escQuote, self.endQuoteChar)

        # [CPYPARSING] update furthest_loc
        self._update_furthest_loc_for_regex(instring, loc, self.flags)
        return loc, ret

    def __str__(self):
        try:
            return super(QuotedString, self).__str__()
        except Exception:
            pass

        if self.strRepr is None:
            self.strRepr = "quoted string, starting with %s ending with %s" % (self.quoteChar, self.endQuoteChar)

        return self.strRepr

    # [CPYPARSING] compile the regex lazily (see _LazyRegexAttr)
    def _compile_lazy_regex(self):
        try:
            return re.compile(self.pattern, self.flags)
        except sre_constants.error:
            warnings.warn("invalid pattern (%s) passed to Regex" % self.pattern,
                          SyntaxWarning, stacklevel=2)
            raise


# [CPYPARSING] compile regexes lazily (see _LazyRegexAttr)
for _lazy_regex_cls in (_WordRegex, Regex, QuotedString):
    _lazy_regex_cls.re = _LazyRegexAttr(False)
    _lazy_regex_cls.re_match = _LazyRegexAttr(True)
del _lazy_regex_cls


class CharsNotIn(Token):
    """Token for matching words composed of characters *not* in a given
    set (will include whitespace in matched characters if not listed in
    the provided exclusion set - see example). Defined with string
    containing all disallowed characters, and an optional minimum,
    maximum, and/or exact length.  The default value for ``min`` is
    1 (a minimum value < 1 is not valid); the default values for
    ``max`` and ``exact`` are 0, meaning no maximum or exact
    length restriction.

    Example::

        # define a comma-separated-value as anything that is not a ','
        csv_value = CharsNotIn(',')
        print(delimitedList(csv_value).parseString("dkls,lsdkjf,s12 34,@!#,213"))

    prints::

        ['dkls', 'lsdkjf', 's12 34', '@!#', '213']
    """
    def __init__(self, notChars, min=1, max=0, exact=0):
        super(CharsNotIn, self).__init__()
        self.skipWhitespace = False
        self.notChars = notChars

        if min < 1:
            raise ValueError("cannot specify a minimum length < 1; use "
                             "Optional(CharsNotIn()) if zero-length char group is permitted")

        self.minLen = min

        if max > 0:
            self.maxLen = max
        else:
            self.maxLen = _MAX_INT

        if exact > 0:
            self.maxLen = exact
            self.minLen = exact

        self.name = _ustr(self)
        self.errmsg = "Expected " + self.name
        self.mayReturnEmpty = (self.minLen == 0)
        self.mayIndexError = False

    # # [CPYPARSING] make safe
    # @returns_excs
    # def parseImpl(self, instring, loc, doActions=True):
    #     if instring[loc] in self.notChars:
    #         return ParseException(instring, loc, self.errmsg, self)

    #     start = loc
    #     loc += 1
    #     notchars = self.notChars
    #     maxlen = min(start + self.maxLen, len(instring))
    #     while loc < maxlen and instring[loc] not in notchars:
    #         loc += 1

    #     if loc - start < self.minLen:
    #         return ParseException(instring, loc, self.errmsg, self)

    #     return loc, instring[start:loc]
    def parseImpl(self, instring, loc, doActions=True):
        if instring[loc] in self.notChars:
            raise _new_ParseException(instring, loc, self.errmsg, self)

        start = loc
        loc += 1
        notchars = self.notChars
        maxlen = min(start + self.maxLen, len(instring))
        while loc < maxlen and instring[loc] not in notchars:
            loc += 1

        if loc - start < self.minLen:
            raise _new_ParseException(instring, loc, self.errmsg, self)

        return loc, instring[start:loc]

    def __str__(self):
        try:
            return super(CharsNotIn, self).__str__()
        except Exception:
            pass

        if self.strRepr is None:
            if len(self.notChars) > 4:
                self.strRepr = "!W:(%s...)" % self.notChars[:4]
            else:
                self.strRepr = "!W:(%s)" % self.notChars

        return self.strRepr

class White(Token):
    """Special matching class for matching whitespace.  Normally,
    whitespace is ignored by pyparsing grammars.  This class is included
    when some whitespace structures are significant.  Define with
    a string containing the whitespace characters to be matched; default
    is ``" \\t\\r\\n"``.  Also takes optional ``min``,
    ``max``, and ``exact`` arguments, as defined for the
    :class:`Word` class.
    """
    whiteStrs = {
        ' ' : '<SP>',
        '\t': '<TAB>',
        '\n': '<LF>',
        '\r': '<CR>',
        '\f': '<FF>',
        u'\u00A0': '<NBSP>',
        u'\u1680': '<OGHAM_SPACE_MARK>',
        u'\u180E': '<MONGOLIAN_VOWEL_SEPARATOR>',
        u'\u2000': '<EN_QUAD>',
        u'\u2001': '<EM_QUAD>',
        u'\u2002': '<EN_SPACE>',
        u'\u2003': '<EM_SPACE>',
        u'\u2004': '<THREE-PER-EM_SPACE>',
        u'\u2005': '<FOUR-PER-EM_SPACE>',
        u'\u2006': '<SIX-PER-EM_SPACE>',
        u'\u2007': '<FIGURE_SPACE>',
        u'\u2008': '<PUNCTUATION_SPACE>',
        u'\u2009': '<THIN_SPACE>',
        u'\u200A': '<HAIR_SPACE>',
        u'\u200B': '<ZERO_WIDTH_SPACE>',
        u'\u202F': '<NNBSP>',
        u'\u205F': '<MMSP>',
        u'\u3000': '<IDEOGRAPHIC_SPACE>',
        }
    def __init__(self, ws=" \t\r\n", min=1, max=0, exact=0):
        super(White, self).__init__()
        self.matchWhite = ws
        self.setWhitespaceChars("".join(c for c in self.whiteChars if c not in self.matchWhite))
        # ~ self.leaveWhitespace()
        self.name = ("".join(White.whiteStrs[c] for c in self.matchWhite))
        self.mayReturnEmpty = True
        self.errmsg = "Expected " + self.name

        self.minLen = min

        if max > 0:
            self.maxLen = max
        else:
            self.maxLen = _MAX_INT

        if exact > 0:
            self.maxLen = exact
            self.minLen = exact

    # # [CPYPARSING] make safe
    # @returns_excs
    # def parseImpl(self, instring, loc, doActions=True):
    #     if instring[loc] not in self.matchWhite:
    #         return ParseException(instring, loc, self.errmsg, self)
    #     start = loc
    #     loc += 1
    #     maxloc = start + self.maxLen
    #     maxloc = min(maxloc, len(instring))
    #     while loc < maxloc and instring[loc] in self.matchWhite:
    #         loc += 1

    #     if loc - start < self.minLen:
    #         return ParseException(instring, loc, self.errmsg, self)

    #     return loc, instring[start:loc]
    def parseImpl(self, instring, loc, doActions=True):
        if instring[loc] not in self.matchWhite:
            raise _new_ParseException(instring, loc, self.errmsg, self)
        start = loc
        loc += 1
        maxloc = start + self.maxLen
        maxloc = min(maxloc, len(instring))
        while loc < maxloc and instring[loc] in self.matchWhite:
            loc += 1

        if loc - start < self.minLen:
            raise _new_ParseException(instring, loc, self.errmsg, self)

        return loc, instring[start:loc]


class _PositionToken(Token):
    def __init__(self):
        super(_PositionToken, self).__init__()
        self.name = self.__class__.__name__
        self.mayReturnEmpty = True
        self.mayIndexError = False

class GoToColumn(_PositionToken):
    """Token to advance to a specific column of input text; useful for
    tabular report scraping.
    """
    def __init__(self, colno):
        super(GoToColumn, self).__init__()
        self.col = colno

    def preParse(self, instring, loc):
        if col(loc, instring) != self.col:
            instrlen = len(instring)
            if self.ignoreExprs:
                loc = self._skipIgnorables(instring, loc)
            while loc < instrlen and instring[loc].isspace() and col(loc, instring) != self.col:
                loc += 1
        return loc

    def parseImpl(self, instring, loc, doActions=True):
        thiscol = col(loc, instring)
        if thiscol > self.col:
            raise _new_ParseException(instring, loc, "Text not in expected column", self)
        newloc = loc + self.col - thiscol
        ret = instring[loc: newloc]
        return newloc, ret


class LineStart(_PositionToken):
    r"""Matches if current position is at the beginning of a line within
    the parse string

    Example::

        test = '''\
        AAA this line
        AAA and this line
          AAA but not this one
        B AAA and definitely not this one
        '''

        for t in (LineStart() + 'AAA' + restOfLine).searchString(test):
            print(t)

    prints::

        ['AAA', ' this line']
        ['AAA', ' and this line']

    """
    def __init__(self):
        super(LineStart, self).__init__()
        self.errmsg = "Expected start of line"

    def parseImpl(self, instring, loc, doActions=True):
        if col(loc, instring) == 1:
            return loc, []
        raise _new_ParseException(instring, loc, self.errmsg, self)

class LineEnd(_PositionToken):
    """Matches if current position is at the end of a line within the
    parse string
    """
    def __init__(self):
        super(LineEnd, self).__init__()
        self.setWhitespaceChars(ParserElement.DEFAULT_WHITE_CHARS.replace("\n", ""))
        self.errmsg = "Expected end of line"

    def parseImpl(self, instring, loc, doActions=True):
        if loc < len(instring):
            if instring[loc] == "\n":
                return loc + 1, "\n"
            else:
                raise _new_ParseException(instring, loc, self.errmsg, self)
        elif loc == len(instring):
            return loc + 1, []
        else:
            raise _new_ParseException(instring, loc, self.errmsg, self)

class StringStart(_PositionToken):
    """Matches if current position is at the beginning of the parse
    string
    """
    def __init__(self):
        super(StringStart, self).__init__()
        self.errmsg = "Expected start of text"

    # # [CPYPARSING] make safe
    # @returns_excs
    # def parseImpl(self, instring, loc, doActions=True):
    #     if loc != 0:
    #         # see if entire string up to here is just whitespace and ignoreables
    #         if loc != self.preParse(instring, 0):
    #             return ParseException(instring, loc, self.errmsg, self)
    #     return loc, []
    def parseImpl(self, instring, loc, doActions=True):
        if loc != 0:
            # see if entire string up to here is just whitespace and ignoreables
            if loc != self.preParse(instring, 0):
                raise _new_ParseException(instring, loc, self.errmsg, self)
        return loc, []

class StringEnd(_PositionToken):
    """Matches if current position is at the end of the parse string
    """
    def __init__(self):
        super(StringEnd, self).__init__()
        self.errmsg = "Expected end of text"

    # # [CPYPARSING] make safe
    # @returns_excs
    # def parseImpl(self, instring, loc, doActions=True):
    #     if loc < len(instring):
    #         return ParseException(instring, loc, self.errmsg, self)
    #     elif loc == len(instring):
    #         return loc + 1, []
    #     elif loc > len(instring):
    #         return loc, []
    #     else:
    #         return ParseException(instring, loc, self.errmsg, self)
    def parseImpl(self, instring, loc, doActions=True):
        if loc < len(instring):
            raise _new_ParseException(instring, loc, self.errmsg, self)
        elif loc == len(instring):
            return loc + 1, []
        elif loc > len(instring):
            return loc, []
        else:
            raise _new_ParseException(instring, loc, self.errmsg, self)

class WordStart(_PositionToken):
    """Matches if the current position is at the beginning of a Word,
    and is not preceded by any character in a given set of
    ``wordChars`` (default= ``printables``). To emulate the
    ``\b`` behavior of regular expressions, use
    ``WordStart(alphanums)``. ``WordStart`` will also match at
    the beginning of the string being parsed, or at the beginning of
    a line.
    """
    def __init__(self, wordChars=printables):
        super(WordStart, self).__init__()
        self.wordChars = set(wordChars)
        self.errmsg = "Not at the start of a word"

    def parseImpl(self, instring, loc, doActions=True):
        if loc != 0:
            if (instring[loc - 1] in self.wordChars
                    or instring[loc] not in self.wordChars):
                raise _new_ParseException(instring, loc, self.errmsg, self)
        return loc, []

class WordEnd(_PositionToken):
    """Matches if the current position is at the end of a Word, and is
    not followed by any character in a given set of ``wordChars``
    (default= ``printables``). To emulate the ``\b`` behavior of
    regular expressions, use ``WordEnd(alphanums)``. ``WordEnd``
    will also match at the end of the string being parsed, or at the end
    of a line.
    """
    def __init__(self, wordChars=printables):
        super(WordEnd, self).__init__()
        self.wordChars = set(wordChars)
        self.skipWhitespace = False
        self.errmsg = "Not at the end of a word"

    def parseImpl(self, instring, loc, doActions=True):
        instrlen = len(instring)
        if instrlen > 0 and loc < instrlen:
            if (instring[loc] in self.wordChars or
                    instring[loc - 1] not in self.wordChars):
                raise _new_ParseException(instring, loc, self.errmsg, self)
        return loc, []


# [CPYPARSING] streamline memoization
# Without memoization, streamlining re-streamlines every non-Forward element once per path
# to it from the root, which on a large grammar with lots of sharing is exponentially many
# times. During a single top-level streamline pass, we instead remember every element for
# which re-running streamline is known to be a no-op (other than resetting its strRepr
# cache) and skip such elements when we see them again. An element is only memoized if all
# the streamline implementations in its MRO are cPyparsing's own, all its children are
# memoized, and none of the conditions that would make re-streamlining it change it hold
# (see _streamline_is_stable). If anything happens during a pass that could change an
# already-memoized element (a _PendingSkip being merged, or a custom streamline
# implementation being run), memoization is turned off for the rest of the pass.
# (only one thread at a time can be in a pass, or while one is, start parsing, since that could use half-streamlined elements)
_streamline_lock = RLock()
_streamline_memo = None  # dict mapping id(elem) -> elem during a top-level streamline pass
_streamline_disabled = False  # whether memoization has been turned off for the current pass
_streamline_kind_cache = None  # dict mapping type -> streamline kind during a pass
_streamline_kinds_by_chain = None  # set below once all classes are defined

cdef object _get_streamline_kind(elem):
    """Determine what kind of streamline implementation elem uses, or None if unknown."""
    elem_dict = getattr(elem, "__dict__", None)
    if elem_dict is not None and "streamline" in elem_dict:
        return None
    elem_type = type(elem)
    kind = _streamline_kind_cache.get(elem_type, False)
    if kind is False:
        chain = tuple(
            cls.__dict__["streamline"]
            for cls in elem_type.__mro__
            if "streamline" in cls.__dict__
        )
        kind = _streamline_kinds_by_chain.get(chain) if _streamline_kinds_by_chain is not None else None
        _streamline_kind_cache[elem_type] = kind
    return kind

cdef bint _streamline_is_stable(elem, kind, dict memo) except -1:
    """Determine whether re-streamlining elem would be a no-op given that elem was just streamlined."""
    if kind == 0:  # ParserElement.streamline
        return True
    if kind == 1:  # ParseElementEnhance.streamline
        expr = elem.expr
        return expr is None or memo.get(id(expr)) is expr
    if kind == 2:  # Forward.streamline
        return bool(elem.streamlined)
    # kind 3 (ParseExpression.streamline and subclasses) or 4 (And.streamline)
    exprs = elem.exprs
    for e in exprs:
        if memo.get(id(e)) is not e:
            return False
    # re-streamlining would collapse nested expressions
    if len(exprs) == 2:
        for other in (exprs[0], exprs[-1]):
            if (other.__class__ == elem.__class__
                    and not other.parseAction
                    and other.resultsName is None
                    and not other.debug):
                return False
    # re-streamlining would collapse _PendingSkips
    if kind == 4 and exprs:
        for e in exprs[:-1]:
            if isinstance(e, ParseExpression) and e.exprs and isinstance(e.exprs[-1], _PendingSkip):
                return False
    return True

cdef _streamline_children_in_pass(exprs):
    """Streamline each element of exprs, using the current pass's memo."""
    for e in exprs:
        memo = _streamline_memo
        if _streamline_disabled:
            e.streamline()
            continue
        if memo.get(id(e)) is e:
            continue
        kind = _get_streamline_kind(e)
        if kind is None:
            # custom streamline implementations could do anything, so stop memoizing
            _disable_streamline_memo()
            e.streamline()
            continue
        e.streamline()
        if not _streamline_disabled and _streamline_is_stable(e, kind, memo):
            memo[id(e)] = e

cdef _streamline_children(exprs):
    """Streamline each element of exprs, starting a new memoized pass if we aren't already in one."""
    global _streamline_memo, _streamline_disabled, _streamline_kind_cache
    with _streamline_lock:
        if _streamline_memo is not None:
            _streamline_children_in_pass(exprs)
            return
        _streamline_memo = {}
        _streamline_disabled = False
        _streamline_kind_cache = {}
        try:
            _streamline_children_in_pass(exprs)
        finally:
            _streamline_memo = None
            _streamline_disabled = False
            _streamline_kind_cache = None

cdef _streamline_to_parse(elem):
    """Streamline elem if it hasn't been yet, waiting for any other thread that's streamlining anything to be done."""
    with _streamline_lock:
        if not elem.streamlined:
            elem.streamline()
        for e in elem.ignoreExprs:
            e.streamline()

cdef _disable_streamline_memo():
    """Turn off streamline memoization for the rest of the current pass (if any)."""
    global _streamline_disabled
    memo = _streamline_memo
    if memo is not None:
        _streamline_disabled = True
        memo.clear()


class ParseExpression(ParserElement):
    """Abstract subclass of ParserElement, for combining and
    post-processing parsed tokens.
    """
    def __init__(self, exprs, savelist=False):
        super(ParseExpression, self).__init__(savelist)
        if isinstance(exprs, _generatorType):
            exprs = list(exprs)

        # [CPYPARSING] use _WatchedLists
        if isinstance(exprs, basestring):
            self.exprs = _WatchedList([self._literalStringClass(exprs)])
        elif isinstance(exprs, ParserElement):
            self.exprs = _WatchedList([exprs])
        elif isinstance(exprs, Iterable):
            exprs = list(exprs)
            # if sequence of strings provided, wrap with Literal
            if any(isinstance(expr, basestring) for expr in exprs):
                # [CPYPARSING] use map not iterator
                exprs = map(lambda e: self._literalStringClass(e) if isinstance(e, basestring) else e, exprs)
            self.exprs = _WatchedList(exprs)
        else:
            try:
                self.exprs = _WatchedList(exprs)
            except TypeError:
                self.exprs = _WatchedList([exprs])
        self.callPreparse = False

    # [CPYPARSING] fix append
    def append(self, other):
        if (self.parseAction
                or self.resultsName is not None
                or self.debug):
            return self.__class__([self, other])
        elif (other.__class__ == self.__class__
                and not other.parseAction
                and other.resultsName is None
                and not other.debug):
            self.exprs += other.exprs
            self.strRepr = None
            self.saveAsList |= other.saveAsList
            if isinstance(self, And):
                self.mayReturnEmpty &= other.mayReturnEmpty
            else:
                self.mayReturnEmpty |= other.mayReturnEmpty
            self.mayIndexError |= other.mayIndexError
        else:
            self.exprs.append(other)
            self.strRepr = None
            if isinstance(self, And):
                self.mayReturnEmpty &= other.mayReturnEmpty
            else:
                self.mayReturnEmpty |= other.mayReturnEmpty
            self.mayIndexError |= other.mayIndexError
            self.saveAsList |= other.saveAsList
        return self

    def leaveWhitespace(self):
        """Extends ``leaveWhitespace`` defined in base class, and also invokes ``leaveWhitespace`` on
           all contained expressions."""
        self.skipWhitespace = False
        self.exprs = _WatchedList([e.copy() for e in self.exprs])  # [CPYPARSING]
        for e in self.exprs:
            e.leaveWhitespace()
        return self

    def ignore(self, other):
        if isinstance(other, Suppress):
            if other not in self.ignoreExprs:
                super(ParseExpression, self).ignore(other)
                for e in self.exprs:
                    e.ignore(self.ignoreExprs[-1])
        else:
            super(ParseExpression, self).ignore(other)
            for e in self.exprs:
                e.ignore(self.ignoreExprs[-1])
        return self

    def __str__(self):
        try:
            return super(ParseExpression, self).__str__()
        except Exception:
            pass

        if self.strRepr is None:
            self.strRepr = "%s:(%s)" % (self.__class__.__name__, _ustr(self.exprs))
        return self.strRepr

    def streamline(self):
        super(ParseExpression, self).streamline()

        # [CPYPARSING] memoize streamlining
        _streamline_children(self.exprs)

        # collapse nested And's of the form And(And(And(a, b), c), d) to And(a, b, c, d)
        # but only if there are no parse actions or resultsNames on the nested And's
        # (likewise for Or's and MatchFirst's)
        if len(self.exprs) == 2:
            other = self.exprs[0]
            # [CPYPARSING] enforce __class__ equality
            if (other.__class__ == self.__class__
                    and not other.parseAction
                    and other.resultsName is None
                    and not other.debug):
                # [CPYPARSING] don't copy exprs
                self.exprs = _WatchedList(other.exprs + [self.exprs[1]])
                self.strRepr = None
                # [CPYPARSING] fix saveAsList, mayReturnEmpty
                self.saveAsList |= other.saveAsList
                if isinstance(self, And):
                    self.mayReturnEmpty &= other.mayReturnEmpty
                else:
                    self.mayReturnEmpty |= other.mayReturnEmpty
                self.mayIndexError |= other.mayIndexError

            other = self.exprs[-1]
            # [CPYPARSING] enforce __class__ equality
            if (other.__class__ == self.__class__
                    and not other.parseAction
                    and other.resultsName is None
                    and not other.debug):
                # [CPYPARSING] don't copy exprs
                self.exprs = _WatchedList(self.exprs[:-1] + other.exprs)
                self.strRepr = None
                # [CPYPARSING] fix saveAsList, mayReturnEmpty
                self.saveAsList |= other.saveAsList
                if isinstance(self, And):
                    self.mayReturnEmpty &= other.mayReturnEmpty
                else:
                    self.mayReturnEmpty |= other.mayReturnEmpty
                self.mayIndexError |= other.mayIndexError

        self.errmsg = "Expected " + _ustr(self)

        return self

    def validate(self, validateTrace=None):
        tmp = (validateTrace if validateTrace is not None else [])[:] + [self]
        for e in self.exprs:
            e.validate(tmp)
        self.checkRecursion([])

    def copy(self):
        ret = super(ParseExpression, self).copy()
        ret.exprs = _WatchedList([e.copy() for e in self.exprs])  # [CPYPARSING]
        return ret

    def _setResultsName(self, name, listAllMatches=False):
        if __diag__.warn_ungrouped_named_tokens_in_collection:
            for e in self.exprs:
                if isinstance(e, ParserElement) and e.resultsName:
                    warnings.warn("{0}: setting results name {1!r} on {2} expression "
                                  "collides with {3!r} on contained expression".format("warn_ungrouped_named_tokens_in_collection",
                                                                                       name,
                                                                                       type(self).__name__,
                                                                                       e.resultsName),
                                  stacklevel=3)

        return super(ParseExpression, self)._setResultsName(name, listAllMatches)


class And(ParseExpression):
    """
    Requires all given :class:`ParseExpression` s to be found in the given order.
    Expressions may be separated by whitespace.
    May be constructed using the ``'+'`` operator.
    May also be constructed using the ``'-'`` operator, which will
    suppress backtracking.

    Example::

        integer = Word(nums)
        name_expr = OneOrMore(Word(alphas))

        expr = And([integer("id"), name_expr("name"), integer("age")])
        # more easily written as:
        expr = integer("id") + name_expr("name") + integer("age")
    """

    class _ErrorStop(Empty):
        def __init__(self, *args, **kwargs):
            super(And._ErrorStop, self).__init__(*args, **kwargs)
            self.name = '-'
            self.leaveWhitespace()

    def __init__(self, exprs, savelist=True):
        exprs = list(exprs)
        if exprs and Ellipsis in exprs:
            tmp = []
            for i, expr in enumerate(exprs):
                if expr is Ellipsis:
                    if i < len(exprs) - 1:
                        skipto_arg = (Empty() + exprs[i + 1]).exprs[-1]
                        tmp.append(SkipTo(skipto_arg)("_skipped*"))
                    else:
                        raise Exception("cannot construct And with sequence ending in ...")
                else:
                    tmp.append(expr)
            exprs[:] = tmp
        super(And, self).__init__(exprs, savelist)
        self.mayReturnEmpty = all(e.mayReturnEmpty for e in self.exprs)
        self.setWhitespaceChars(self.exprs[0].whiteChars)
        self.skipWhitespace = self.exprs[0].skipWhitespace
        self.callPreparse = True

    def streamline(self):
        # collapse any _PendingSkip's
        if self.exprs:
            if any(isinstance(e, ParseExpression) and e.exprs and isinstance(e.exprs[-1], _PendingSkip)
                   for e in self.exprs[:-1]):
                # [CPYPARSING] this modifies other elements, so stop memoizing streamlining
                _disable_streamline_memo()
                for i, e in enumerate(self.exprs[:-1]):
                    if e is None:
                        continue
                    if (isinstance(e, ParseExpression)
                            and e.exprs and isinstance(e.exprs[-1], _PendingSkip)):
                        e.exprs[-1] = e.exprs[-1] + self.exprs[i + 1]
                        self.exprs[i + 1] = None
                self.exprs = _WatchedList([e for e in self.exprs if e is not None])  # [CPYPARSING]

        super(And, self).streamline()
        self.mayReturnEmpty = all(e.mayReturnEmpty for e in self.exprs)
        return self

    # # [CPYPARSING] make safe
    # @returns_excs
    # def parseImpl(self, instring, loc, doActions=True):
    #     # pass False as last arg to _parse for first element, since we already
    #     # pre-parsed the string as part of our And pre-parsing
    #     got = maybe_make_safe(self.exprs[0]._parse)(instring, loc, doActions, callPreParse=False)
    #     if isinstance(got, Exception):
    #         return got
    #     loc, resultlist = got
    #     errorStop = False
    #     for e in self.exprs[1:]:
    #         if isinstance(e, And._ErrorStop):
    #             errorStop = True
    #             continue
    #         if errorStop:
    #             try:
    #                 got = maybe_make_safe(e._parse)(instring, loc,)
    #             except Exception as exc:
    #                 got = exc
    #             if isinstance(got, ParseSyntaxException):
    #                 return got
    #             elif isinstance(got, ParseBaseException):
    #                 got.__traceback__ = None
    #                 return ParseSyntaxException._from_exception(got)
    #             elif isinstance(got, IndexError):
    #                 return ParseSyntaxException(instring, len(instring), self.errmsg, self)
    #             else:
    #                 loc, exprtokens = got
    #         else:
    #             loc, exprtokens = e._parse(instring, loc, doActions)
    #         if exprtokens or exprtokens.haskeys():
    #             resultlist += exprtokens
    #     return loc, resultlist
    def parseImpl(self, instring, loc, doActions=True):
        # [CPYPARSING] use the C-level parser (see _parse_and)
        return _parseImpl_from_python(self, instring, loc, doActions, _IMPL_AND)

    def __iadd__(self, other):
        if isinstance(other, basestring):
            other = self._literalStringClass(other)
        return self.append(other)  # And([self, other])

    def checkRecursion(self, parseElementList):
        subRecCheckList = parseElementList[:] + [self]
        for e in self.exprs:
            e.checkRecursion(subRecCheckList)
            if not e.mayReturnEmpty:
                break

    def __str__(self):
        if hasattr(self, "name"):
            return self.name

        if self.strRepr is None:
            self.strRepr = "{" + " ".join(_ustr(e) for e in self.exprs) + "}"

        return self.strRepr


class Or(ParseExpression):
    """Requires that at least one :class:`ParseExpression` is found. If
    two expressions match, the expression that matches the longest
    string will be used. May be constructed using the ``'^'``
    operator.

    Example::

        # construct Or using '^' operator

        number = Word(nums) ^ Combine(Word(nums) + '.' + Word(nums))
        print(number.searchString("123 3.1416 789"))

    prints::

        [['123'], ['3.1416'], ['789']]
    """
    def __init__(self, exprs, savelist=False):
        super(Or, self).__init__(exprs, savelist)
        if self.exprs:
            self.mayReturnEmpty = any(e.mayReturnEmpty for e in self.exprs)
        else:
            self.mayReturnEmpty = True

    def streamline(self):
        super(Or, self).streamline()
        if __compat__.collect_all_And_tokens:
            self.saveAsList = any(e.saveAsList for e in self.exprs)
        return self

    def parseImpl(self, instring, loc, doActions=True):
        maxExcLoc = -1
        maxException = None
        matches = []
        for e in self.exprs:
            try:
                loc2 = e.tryParse(instring, loc)
            except ParseException as err:
                err.__traceback__ = None
                if err.loc > maxExcLoc:
                    maxException = err
                    maxExcLoc = err.loc
            except IndexError:
                if len(instring) > maxExcLoc:
                    maxException = ParseException(instring, len(instring), e.errmsg, self)
                    maxExcLoc = len(instring)
            else:
                # save match among all matches, to retry longest to shortest
                matches.append((loc2, e))

        if matches:
            # re-evaluate all matches in descending order of length of match, in case attached actions
            # might change whether or how much they match of the input.
            matches.sort(key=itemgetter(0), reverse=True)

            if not doActions:
                # no further conditions or parse actions to change the selection of
                # alternative, so the first match will be the best match
                best_expr = matches[0][1]
                return best_expr._parse(instring, loc, doActions)

            longest = -1, None
            for loc1, expr1 in matches:
                if loc1 <= longest[0]:
                    # already have a longer match than this one will deliver, we are done
                    return longest

                try:
                    loc2, toks = expr1._parse(instring, loc, doActions)
                except ParseException as err:
                    err.__traceback__ = None
                    if err.loc > maxExcLoc:
                        maxException = err
                        maxExcLoc = err.loc
                else:
                    if loc2 >= loc1:
                        return loc2, toks
                    # didn't match as much as before
                    elif loc2 > longest[0]:
                        longest = loc2, toks

            if longest != (-1, None):
                return longest

        if maxException is not None:
            maxException.msg = self.errmsg
            raise maxException
        else:
            raise _new_ParseException(instring, loc, "no defined alternatives to match", self)


    def __ixor__(self, other):
        if isinstance(other, basestring):
            other = self._literalStringClass(other)
        return self.append(other)  # Or([self, other])

    def __str__(self):
        if hasattr(self, "name"):
            return self.name

        if self.strRepr is None:
            self.strRepr = "{" + " ^ ".join(_ustr(e) for e in self.exprs) + "}"

        return self.strRepr

    def checkRecursion(self, parseElementList):
        subRecCheckList = parseElementList[:] + [self]
        for e in self.exprs:
            e.checkRecursion(subRecCheckList)

    def _setResultsName(self, name, listAllMatches=False):
        if (not __compat__.collect_all_And_tokens
                and __diag__.warn_multiple_tokens_in_named_alternation):
            if any(isinstance(e, And) for e in self.exprs):
                warnings.warn("{0}: setting results name {1!r} on {2} expression "
                              "may only return a single token for an And alternative, "
                              "in future will return the full list of tokens".format(
                    "warn_multiple_tokens_in_named_alternation", name, type(self).__name__),
                    stacklevel=3)

        return super(Or, self)._setResultsName(name, listAllMatches)


class MatchFirst(ParseExpression):
    """Requires that at least one :class:`ParseExpression` is found. If
    two expressions match, the first one listed is the one that will
    match. May be constructed using the ``'|'`` operator.

    Example::

        # construct MatchFirst using '|' operator

        # watch the order of expressions to match
        number = Word(nums) | Combine(Word(nums) + '.' + Word(nums))
        print(number.searchString("123 3.1416 789")) #  Fail! -> [['123'], ['3'], ['1416'], ['789']]

        # put more selective expression first
        number = Combine(Word(nums) + '.' + Word(nums)) | Word(nums)
        print(number.searchString("123 3.1416 789")) #  Better -> [['123'], ['3.1416'], ['789']]
    """
    def __init__(self, exprs, savelist=False):
        super(MatchFirst, self).__init__(exprs, savelist)
        if self.exprs:
            self.mayReturnEmpty = any(e.mayReturnEmpty for e in self.exprs)
        else:
            self.mayReturnEmpty = True

    def streamline(self):
        super(MatchFirst, self).streamline()
        if __compat__.collect_all_And_tokens:
            self.saveAsList = any(e.saveAsList for e in self.exprs)
        return self

    # [CPYPARSING] add adaptive mode constants
    adaptive_usage = None
    expr_order = None

    # [CPYPARSING] add setAdaptiveMode
    @classmethod
    def setAdaptiveMode(
        cls,
        on,
        usage_weight=1,
        allow_unused_expr_order=False,
        # performance-tuned (note: adaptive_usage_check_rate should be prime or None)
        adaptive_usage_check_rate=7,
    ):
        """DO NOT USE UNLESS YOU KNOW WHAT YOU ARE DOING."""
        cls.adaptive_mode = on
        cls.usage_weight = usage_weight
        cls.allow_unused_expr_order = allow_unused_expr_order
        cls.adaptive_usage_check_rate = adaptive_usage_check_rate
        # [CPYPARSING] whether to use _parse_adaptive_match_first depends on this
        _forget_ready()

    # [CPYPARSING] implement adaptive mode
    def parseImpl(self, instring, loc, doActions=True):
        # [CPYPARSING] use the C-level parser (see _parse_match_first)
        return _parseImpl_from_python(self, instring, loc, doActions, _IMPL_ADAPTIVE_MATCH_FIRST if self.adaptive_mode or self.adaptive_usage is not None else _IMPL_MATCH_FIRST)

    def __ior__(self, other):
        if isinstance(other, basestring):
            other = self._literalStringClass(other)
        return self.append(other)  # MatchFirst([self, other])

    def __str__(self):
        if hasattr(self, "name"):
            return self.name

        if self.strRepr is None:
            self.strRepr = "{" + " | ".join(_ustr(e) for e in self.exprs) + "}"

        return self.strRepr

    def checkRecursion(self, parseElementList):
        subRecCheckList = parseElementList[:] + [self]
        for e in self.exprs:
            e.checkRecursion(subRecCheckList)

    def _setResultsName(self, name, listAllMatches=False):
        if (not __compat__.collect_all_And_tokens
                and __diag__.warn_multiple_tokens_in_named_alternation):
            if any(isinstance(e, And) for e in self.exprs):
                warnings.warn("{0}: setting results name {1!r} on {2} expression "
                              "may only return a single token for an And alternative, "
                              "in future will return the full list of tokens".format(
                    "warn_multiple_tokens_in_named_alternation", name, type(self).__name__),
                    stacklevel=3)

        return super(MatchFirst, self)._setResultsName(name, listAllMatches)

# [CPYPARSING] initialize adaptive mode to off
MatchFirst.setAdaptiveMode(False)

class Each(ParseExpression):
    """Requires all given :class:`ParseExpression` s to be found, but in
    any order. Expressions may be separated by whitespace.

    May be constructed using the ``'&'`` operator.

    Example::

        color = oneOf("RED ORANGE YELLOW GREEN BLUE PURPLE BLACK WHITE BROWN")
        shape_type = oneOf("SQUARE CIRCLE TRIANGLE STAR HEXAGON OCTAGON")
        integer = Word(nums)
        shape_attr = "shape:" + shape_type("shape")
        posn_attr = "posn:" + Group(integer("x") + ',' + integer("y"))("posn")
        color_attr = "color:" + color("color")
        size_attr = "size:" + integer("size")

        # use Each (using operator '&') to accept attributes in any order
        # (shape and posn are required, color and size are optional)
        shape_spec = shape_attr & posn_attr & Optional(color_attr) & Optional(size_attr)

        shape_spec.runTests('''
            shape: SQUARE color: BLACK posn: 100, 120
            shape: CIRCLE size: 50 color: BLUE posn: 50,80
            color:GREEN size:20 shape:TRIANGLE posn:20,40
            '''
            )

    prints::

        shape: SQUARE color: BLACK posn: 100, 120
        ['shape:', 'SQUARE', 'color:', 'BLACK', 'posn:', ['100', ',', '120']]
        - color: BLACK
        - posn: ['100', ',', '120']
          - x: 100
          - y: 120
        - shape: SQUARE


        shape: CIRCLE size: 50 color: BLUE posn: 50,80
        ['shape:', 'CIRCLE', 'size:', '50', 'color:', 'BLUE', 'posn:', ['50', ',', '80']]
        - color: BLUE
        - posn: ['50', ',', '80']
          - x: 50
          - y: 80
        - shape: CIRCLE
        - size: 50


        color: GREEN size: 20 shape: TRIANGLE posn: 20,40
        ['color:', 'GREEN', 'size:', '20', 'shape:', 'TRIANGLE', 'posn:', ['20', ',', '40']]
        - color: GREEN
        - posn: ['20', ',', '40']
          - x: 20
          - y: 40
        - shape: TRIANGLE
        - size: 20
    """
    def __init__(self, exprs, savelist=True):
        super(Each, self).__init__(exprs, savelist)
        self.mayReturnEmpty = all(e.mayReturnEmpty for e in self.exprs)
        self.skipWhitespace = True
        self.initExprGroups = True
        self.saveAsList = True

    def streamline(self):
        super(Each, self).streamline()
        self.mayReturnEmpty = all(e.mayReturnEmpty for e in self.exprs)
        return self

    def parseImpl(self, instring, loc, doActions=True):
        if self.initExprGroups:
            self.opt1map = dict((id(e.expr), e) for e in self.exprs if isinstance(e, Optional))
            opt1 = [e.expr for e in self.exprs if isinstance(e, Optional)]
            opt2 = [e for e in self.exprs if e.mayReturnEmpty and not isinstance(e, (Optional, Regex))]
            self.optionals = opt1 + opt2
            self.multioptionals = [e.expr for e in self.exprs if isinstance(e, ZeroOrMore)]
            self.multirequired = [e.expr for e in self.exprs if isinstance(e, OneOrMore)]
            self.required = [e for e in self.exprs if not isinstance(e, (Optional, ZeroOrMore, OneOrMore))]
            self.required += self.multirequired
            self.initExprGroups = False
        tmpLoc = loc
        tmpReqd = self.required[:]
        tmpOpt  = self.optionals[:]
        matchOrder = []

        keepMatching = True
        while keepMatching:
            tmpExprs = tmpReqd + tmpOpt + self.multioptionals + self.multirequired
            failed = []
            for e in tmpExprs:
                try:
                    tmpLoc = e.tryParse(instring, tmpLoc)
                except ParseException:
                    failed.append(e)
                else:
                    matchOrder.append(self.opt1map.get(id(e), e))
                    if e in tmpReqd:
                        tmpReqd.remove(e)
                    elif e in tmpOpt:
                        tmpOpt.remove(e)
            if len(failed) == len(tmpExprs):
                keepMatching = False

        if tmpReqd:
            missing = ", ".join(_ustr(e) for e in tmpReqd)
            raise ParseException(instring, loc, "Missing one or more required elements (%s)" % missing)

        # add any unmatched Optionals, in case they have default values defined
        matchOrder += [e for e in self.exprs if isinstance(e, Optional) and e.expr in tmpOpt]

        resultlist = []
        for e in matchOrder:
            loc, results = e._parse(instring, loc, doActions)
            resultlist.append(results)

        finalResults = sum(resultlist, ParseResults([]))
        return loc, finalResults

    def __str__(self):
        if hasattr(self, "name"):
            return self.name

        if self.strRepr is None:
            self.strRepr = "{" + " & ".join(_ustr(e) for e in self.exprs) + "}"

        return self.strRepr

    def checkRecursion(self, parseElementList):
        subRecCheckList = parseElementList[:] + [self]
        for e in self.exprs:
            e.checkRecursion(subRecCheckList)


class ParseElementEnhance(ParserElement):
    """Abstract subclass of :class:`ParserElement`, for combining and
    post-processing parsed tokens.
    """
    def __init__(self, expr, savelist=False):
        super(ParseElementEnhance, self).__init__(savelist)
        if isinstance(expr, basestring):
            if issubclass(self._literalStringClass, Token):
                expr = self._literalStringClass(expr)
            else:
                expr = self._literalStringClass(Literal(expr))
        self.expr = expr
        self.strRepr = None
        if expr is not None:
            self.mayIndexError = expr.mayIndexError
            self.mayReturnEmpty = expr.mayReturnEmpty
            self.setWhitespaceChars(expr.whiteChars)
            self.skipWhitespace = expr.skipWhitespace
            self.saveAsList = expr.saveAsList
            self.callPreparse = expr.callPreparse
            self.ignoreExprs.extend(expr.ignoreExprs)

    # # [CPYPARSING] make safe
    # @returns_excs
    # def parseImpl(self, instring, loc, doActions=True):
    #     if self.expr is not None:
    #         return maybe_make_safe(self.expr._parse)(instring, loc, doActions, callPreParse=False)
    #     else:
    #         return ParseException("", loc, self.errmsg, self)
    def parseImpl(self, instring, loc, doActions=True):
        # [CPYPARSING] use the C-level parser (see _parse_enhance)
        return _parseImpl_from_python(self, instring, loc, doActions, _IMPL_ENHANCE)


    def leaveWhitespace(self):
        self.skipWhitespace = False
        self.expr = self.expr.copy()
        if self.expr is not None:
            self.expr.leaveWhitespace()
        return self

    def ignore(self, other):
        if isinstance(other, Suppress):
            if other not in self.ignoreExprs:
                super(ParseElementEnhance, self).ignore(other)
                if self.expr is not None:
                    self.expr.ignore(self.ignoreExprs[-1])
        else:
            super(ParseElementEnhance, self).ignore(other)
            if self.expr is not None:
                self.expr.ignore(self.ignoreExprs[-1])
        return self

    def streamline(self):
        super(ParseElementEnhance, self).streamline()
        if self.expr is not None:
            # [CPYPARSING] memoize streamlining
            _streamline_children((self.expr,))
        return self

    def checkRecursion(self, parseElementList):
        if self in parseElementList:
            raise RecursiveGrammarException(parseElementList + [self])
        subRecCheckList = parseElementList[:] + [self]
        if self.expr is not None:
            self.expr.checkRecursion(subRecCheckList)

    def validate(self, validateTrace=None):
        if validateTrace is None:
            validateTrace = []
        tmp = validateTrace[:] + [self]
        if self.expr is not None:
            self.expr.validate(tmp)
        self.checkRecursion([])

    def __str__(self):
        try:
            return super(ParseElementEnhance, self).__str__()
        except Exception:
            pass

        if self.strRepr is None and self.expr is not None:
            self.strRepr = "%s:(%s)" % (self.__class__.__name__, _ustr(self.expr))
        return self.strRepr


class FollowedBy(ParseElementEnhance):
    """Lookahead matching of the given parse expression.
    ``FollowedBy`` does *not* advance the parsing position within
    the input string, it only verifies that the specified parse
    expression matches at the current position.  ``FollowedBy``
    always returns a null token list. If any results names are defined
    in the lookahead expression, those *will* be returned for access by
    name.

    Example::

        # use FollowedBy to match a label only if it is followed by a ':'
        data_word = Word(alphas)
        label = data_word + FollowedBy(':')
        attr_expr = Group(label + Suppress(':') + OneOrMore(data_word, stopOn=label).setParseAction(' '.join))

        OneOrMore(attr_expr).parseString("shape: SQUARE color: BLACK posn: upper left").pprint()

    prints::

        [['shape', 'SQUARE'], ['color', 'BLACK'], ['posn', 'upper left']]
    """
    def __init__(self, expr):
        super(FollowedBy, self).__init__(expr)
        self.mayReturnEmpty = True

    # # [CPYPARSING] make safe
    # @returns_excs
    # def parseImpl(self, instring, loc, doActions=True):
    #     # by using self._expr.parse and deleting the contents of the returned ParseResults list
    #     # we keep any named results that were defined in the FollowedBy expression
    #     got = maybe_make_safe(self.expr._parse)(instring, loc, doActions=doActions)
    #     if isinstance(got, Exception):
    #         return got

    #     _, ret = got
    #     del ret[:]

    #     return loc, ret
    def parseImpl(self, instring, loc, doActions=True):
        # [CPYPARSING] use the C-level parser (see _parse_followed_by)
        return _parseImpl_from_python(self, instring, loc, doActions, _IMPL_FOLLOWED_BY)


class PrecededBy(ParseElementEnhance):
    """Lookbehind matching of the given parse expression.
    ``PrecededBy`` does not advance the parsing position within the
    input string, it only verifies that the specified parse expression
    matches prior to the current position.  ``PrecededBy`` always
    returns a null token list, but if a results name is defined on the
    given expression, it is returned.

    Parameters:

     - expr - expression that must match prior to the current parse
       location
     - retreat - (default= ``None``) - (int) maximum number of characters
       to lookbehind prior to the current parse location

    If the lookbehind expression is a string, Literal, Keyword, or
    a Word or CharsNotIn with a specified exact or maximum length, then
    the retreat parameter is not required. Otherwise, retreat must be
    specified to give a maximum number of characters to look back from
    the current parse position for a lookbehind match.

    Example::

        # VB-style variable names with type prefixes
        int_var = PrecededBy("#") + pyparsing_common.identifier
        str_var = PrecededBy("$") + pyparsing_common.identifier

    """
    def __init__(self, expr, retreat=None):
        super(PrecededBy, self).__init__(expr)
        self.expr = self.expr().leaveWhitespace()
        self.mayReturnEmpty = True
        self.mayIndexError = False
        self.exact = False
        if isinstance(expr, str):
            retreat = len(expr)
            self.exact = True
        elif isinstance(expr, (Literal, Keyword)):
            retreat = expr.matchLen
            self.exact = True
        elif isinstance(expr, (Word, CharsNotIn)) and expr.maxLen != _MAX_INT:
            retreat = expr.maxLen
            self.exact = True
        elif isinstance(expr, _PositionToken):
            retreat = 0
            self.exact = True
        self.retreat = retreat
        self.errmsg = "not preceded by " + str(expr)
        self.skipWhitespace = False
        self.parseAction.append(lambda s, l, t: t.__delitem__(slice(None, None)))

    def parseImpl(self, instring, loc=0, doActions=True):
        if self.exact:
            if loc < self.retreat:
                raise ParseException(instring, loc, self.errmsg)
            start = loc - self.retreat
            _, ret = self.expr._parse(instring, start)
        else:
            # retreat specified a maximum lookbehind window, iterate
            test_expr = self.expr + StringEnd()
            instring_slice = instring[max(0, loc - self.retreat):loc]
            last_expr = ParseException(instring, loc, self.errmsg)
            for offset in range(1, min(loc, self.retreat + 1)+1):
                try:
                    # print('trying', offset, instring_slice, repr(instring_slice[loc - offset:]))
                    _, ret = test_expr._parse(instring_slice, len(instring_slice) - offset)
                except ParseBaseException as pbe:
                    last_expr = pbe
                else:
                    break
            else:
                raise last_expr
        return loc, ret


class NotAny(ParseElementEnhance):
    """Lookahead to disallow matching with the given parse expression.
    ``NotAny`` does *not* advance the parsing position within the
    input string, it only verifies that the specified parse expression
    does *not* match at the current position.  Also, ``NotAny`` does
    *not* skip over leading whitespace. ``NotAny`` always returns
    a null token list.  May be constructed using the '~' operator.

    Example::

        AND, OR, NOT = map(CaselessKeyword, "AND OR NOT".split())

        # take care not to mistake keywords for identifiers
        ident = ~(AND | OR | NOT) + Word(alphas)
        boolean_term = Optional(NOT) + ident

        # very crude boolean expression - to support parenthesis groups and
        # operation hierarchy, use infixNotation
        boolean_expr = boolean_term + ZeroOrMore((AND | OR) + boolean_term)

        # integers that are followed by "." are actually floats
        integer = Word(nums) + ~Char(".")
    """
    def __init__(self, expr):
        super(NotAny, self).__init__(expr)
        # ~ self.leaveWhitespace()
        self.skipWhitespace = False  # do NOT use self.leaveWhitespace(), don't want to propagate to exprs
        self.mayReturnEmpty = True
        self.errmsg = "Found unwanted token, " + _ustr(self.expr)

    # # [CPYPARSING] make safe
    # @returns_excs
    # def parseImpl(self, instring, loc, doActions=True):
    #     if self.expr.canParseNext(instring, loc):
    #         return ParseException(instring, loc, self.errmsg, self)
    #     return loc, []
    def parseImpl(self, instring, loc, doActions=True):
        # [CPYPARSING] use the C-level parser (see _parse_not_any)
        return _parseImpl_from_python(self, instring, loc, doActions, _IMPL_NOT_ANY)

    def __str__(self):
        if hasattr(self, "name"):
            return self.name

        if self.strRepr is None:
            self.strRepr = "~{" + _ustr(self.expr) + "}"

        return self.strRepr

class _MultipleMatch(ParseElementEnhance):
    def __init__(self, expr, stopOn=None):
        super(_MultipleMatch, self).__init__(expr)
        self.saveAsList = True
        ender = stopOn
        if isinstance(ender, basestring):
            ender = self._literalStringClass(ender)
        self.stopOn(ender)

    def stopOn(self, ender):
        if isinstance(ender, basestring):
            ender = self._literalStringClass(ender)
        self.not_ender = ~ender if ender is not None else None
        return self

    # # [CPYPARSING] make safe
    # @returns_excs
    # def parseImpl(self, instring, loc, doActions=True):
    #     self_expr_parse = maybe_make_safe(self.expr._parse)
    #     self_skip_ignorables = self._skipIgnorables
    #     check_ender = self.not_ender is not None
    #     if check_ender:
    #         try_not_ender = maybe_make_safe(self.not_ender.tryParse)

    #     # must be at least one (but first see if we are the stopOn sentinel;
    #     # if so, fail)
    #     if check_ender:
    #         got = try_not_ender(instring, loc)
    #         if isinstance(got, Exception):
    #             return got

    #     got = self_expr_parse(instring, loc, doActions, callPreParse=False)
    #     if isinstance(got, Exception):
    #         return got
    #     loc, tokens = got

    #     got_error = None
    #     try:
    #         hasIgnoreExprs = (not not self.ignoreExprs)
    #         while 1:
    #             if check_ender:
    #                 try:
    #                     got = try_not_ender(instring, loc)
    #                 except Exception as exc:
    #                     got = exc
    #                 if isinstance(got, Exception):
    #                     got_error = got
    #                     break
    #             if hasIgnoreExprs:
    #                 preloc = self_skip_ignorables(instring, loc)
    #             else:
    #                 preloc = loc
    #             try:
    #                 got = self_expr_parse(instring, preloc, doActions)
    #             except Exception as exc:
    #                 got = exc
    #             if isinstance(got, Exception):
    #                 got_error = got
    #                 break
    #             loc, tmptokens = got
    #             if tmptokens or tmptokens.haskeys():
    #                 tokens += tmptokens
    #     except Exception as err:
    #         got_error = err
    #     if not isinstance(got_error, (ParseException, IndexError)):
    #         return got_error

    #     return loc, tokens
    def parseImpl(self, instring, loc, doActions=True):
        # [CPYPARSING] use the C-level parser (see _parse_multiple)
        return _parseImpl_from_python(self, instring, loc, doActions, _IMPL_MULTIPLE)

    def _setResultsName(self, name, listAllMatches=False):
        if __diag__.warn_ungrouped_named_tokens_in_collection:
            for e in [self.expr] + getattr(self.expr, 'exprs', []):
                if isinstance(e, ParserElement) and e.resultsName:
                    warnings.warn("{0}: setting results name {1!r} on {2} expression "
                                  "collides with {3!r} on contained expression".format("warn_ungrouped_named_tokens_in_collection",
                                                                                       name,
                                                                                       type(self).__name__,
                                                                                       e.resultsName),
                                  stacklevel=3)

        return super(_MultipleMatch, self)._setResultsName(name, listAllMatches)


class OneOrMore(_MultipleMatch):
    """Repetition of one or more of the given expression.

    Parameters:
     - expr - expression that must match one or more times
     - stopOn - (default= ``None``) - expression for a terminating sentinel
          (only required if the sentinel would ordinarily match the repetition
          expression)

    Example::

        data_word = Word(alphas)
        label = data_word + FollowedBy(':')
        attr_expr = Group(label + Suppress(':') + OneOrMore(data_word).setParseAction(' '.join))

        text = "shape: SQUARE posn: upper left color: BLACK"
        OneOrMore(attr_expr).parseString(text).pprint()  # Fail! read 'color' as data instead of next label -> [['shape', 'SQUARE color']]

        # use stopOn attribute for OneOrMore to avoid reading label string as part of the data
        attr_expr = Group(label + Suppress(':') + OneOrMore(data_word, stopOn=label).setParseAction(' '.join))
        OneOrMore(attr_expr).parseString(text).pprint() # Better -> [['shape', 'SQUARE'], ['posn', 'upper left'], ['color', 'BLACK']]

        # could also be written as
        (attr_expr * (1,)).parseString(text).pprint()
    """

    def __str__(self):
        if hasattr(self, "name"):
            return self.name

        if self.strRepr is None:
            self.strRepr = "{" + _ustr(self.expr) + "}..."

        return self.strRepr

class ZeroOrMore(_MultipleMatch):
    """Optional repetition of zero or more of the given expression.

    Parameters:
     - expr - expression that must match zero or more times
     - stopOn - (default= ``None``) - expression for a terminating sentinel
          (only required if the sentinel would ordinarily match the repetition
          expression)

    Example: similar to :class:`OneOrMore`
    """
    def __init__(self, expr, stopOn=None):
        super(ZeroOrMore, self).__init__(expr, stopOn=stopOn)
        self.mayReturnEmpty = True

    # # [CPYPARSING] make safe
    # @returns_excs
    # def parseImpl(self, instring, loc, doActions=True):
    #     try:
    #         got = maybe_make_safe(super(ZeroOrMore, self).parseImpl)(instring, loc, doActions)
    #     except Exception as exc:
    #         got = exc
    #     if isinstance(got, (ParseException, IndexError)):
    #         return loc, []
    #     return got
    def parseImpl(self, instring, loc, doActions=True):
        # [CPYPARSING] use the C-level parser (see _parse_multiple)
        return _parseImpl_from_python(self, instring, loc, doActions, _IMPL_ZERO_OR_MORE)

    def __str__(self):
        if hasattr(self, "name"):
            return self.name

        if self.strRepr is None:
            self.strRepr = "[" + _ustr(self.expr) + "]..."

        return self.strRepr


class _NullToken(object):
    def __bool__(self):
        return False
    __nonzero__ = __bool__
    def __str__(self):
        return ""

class Optional(ParseElementEnhance):
    """Optional matching of the given expression.

    Parameters:
     - expr - expression that must match zero or more times
     - default (optional) - value to be returned if the optional expression is not found.

    Example::

        # US postal code can be a 5-digit zip, plus optional 4-digit qualifier
        zip = Combine(Word(nums, exact=5) + Optional('-' + Word(nums, exact=4)))
        zip.runTests('''
            # traditional ZIP code
            12345

            # ZIP+4 form
            12101-0001

            # invalid ZIP
            98765-
            ''')

    prints::

        # traditional ZIP code
        12345
        ['12345']

        # ZIP+4 form
        12101-0001
        ['12101-0001']

        # invalid ZIP
        98765-
             ^
        FAIL: Expected end of text (at char 5), (line:1, col:6)
    """
    __optionalNotMatched = _NullToken()

    def __init__(self, expr, default=__optionalNotMatched):
        super(Optional, self).__init__(expr, savelist=False)
        self.saveAsList = self.expr.saveAsList
        self.defaultValue = default
        self.mayReturnEmpty = True

    # # [CPYPARSING] make safe
    # @returns_excs
    # def parseImpl(self, instring, loc, doActions=True):
    #     try:
    #         got = maybe_make_safe(self.expr._parse)(instring, loc, doActions, callPreParse=False)
    #     except Exception as exc:
    #         got = exc
    #     if isinstance(got, (ParseException, IndexError)):
    #         if self.defaultValue is not self.__optionalNotMatched:
    #             if self.expr.resultsName:
    #                 tokens = ParseResults([self.defaultValue])
    #                 tokens[self.expr.resultsName] = self.defaultValue
    #             else:
    #                 tokens = [self.defaultValue]
    #         else:
    #             tokens = []
    #     elif isinstance(got, Exception):
    #         return got
    #     else:
    #         loc, tokens = got
    #     return loc, tokens
    def parseImpl(self, instring, loc, doActions=True):
        # [CPYPARSING] use the C-level parser (see _parse_optional)
        return _parseImpl_from_python(self, instring, loc, doActions, _IMPL_OPTIONAL)

    def __str__(self):
        if hasattr(self, "name"):
            return self.name

        if self.strRepr is None:
            self.strRepr = "[" + _ustr(self.expr) + "]"

        return self.strRepr

class SkipTo(ParseElementEnhance):
    """Token for skipping over all undefined text until the matched
    expression is found.

    Parameters:
     - expr - target expression marking the end of the data to be skipped
     - include - (default= ``False``) if True, the target expression is also parsed
          (the skipped text and target expression are returned as a 2-element list).
     - ignore - (default= ``None``) used to define grammars (typically quoted strings and
          comments) that might contain false matches to the target expression
     - failOn - (default= ``None``) define expressions that are not allowed to be
          included in the skipped test; if found before the target expression is found,
          the SkipTo is not a match

    Example::

        report = '''
            Outstanding Issues Report - 1 Jan 2000

               # | Severity | Description                               |  Days Open
            -----+----------+-------------------------------------------+-----------
             101 | Critical | Intermittent system crash                 |          6
              94 | Cosmetic | Spelling error on Login ('log|n')         |         14
              79 | Minor    | System slow when running too many reports |         47
            '''
        integer = Word(nums)
        SEP = Suppress('|')
        # use SkipTo to simply match everything up until the next SEP
        # - ignore quoted strings, so that a '|' character inside a quoted string does not match
        # - parse action will call token.strip() for each matched token, i.e., the description body
        string_data = SkipTo(SEP, ignore=quotedString)
        string_data.setParseAction(tokenMap(str.strip))
        ticket_expr = (integer("issue_num") + SEP
                      + string_data("sev") + SEP
                      + string_data("desc") + SEP
                      + integer("days_open"))

        for tkt in ticket_expr.searchString(report):
            print tkt.dump()

    prints::

        ['101', 'Critical', 'Intermittent system crash', '6']
        - days_open: 6
        - desc: Intermittent system crash
        - issue_num: 101
        - sev: Critical
        ['94', 'Cosmetic', "Spelling error on Login ('log|n')", '14']
        - days_open: 14
        - desc: Spelling error on Login ('log|n')
        - issue_num: 94
        - sev: Cosmetic
        ['79', 'Minor', 'System slow when running too many reports', '47']
        - days_open: 47
        - desc: System slow when running too many reports
        - issue_num: 79
        - sev: Minor
    """
    # [CPYPARSING] use kwargs to detect include
    def __init__(self, other, ignore=None, failOn=None, **kwargs):
        include_ = kwargs.get("include", False)  # include=False

        super(SkipTo, self).__init__(other)
        self.ignoreExpr = ignore
        self.mayReturnEmpty = True
        self.mayIndexError = False
        # [CPYPARSING] include_
        self.includeMatch = include_
        self.saveAsList = False
        if isinstance(failOn, basestring):
            self.failOn = self._literalStringClass(failOn)
        else:
            self.failOn = failOn
        self.errmsg = "No match found for " + _ustr(self.expr)

    def parseImpl(self, instring, loc, doActions=True):
        startloc = loc
        instrlen = len(instring)
        expr = self.expr
        expr_parse = self.expr._parse
        self_failOn_canParseNext = self.failOn.canParseNext if self.failOn is not None else None
        self_ignoreExpr_tryParse = self.ignoreExpr.tryParse if self.ignoreExpr is not None else None

        tmploc = loc
        while tmploc <= instrlen:
            if self_failOn_canParseNext is not None:
                # break if failOn expression matches
                if self_failOn_canParseNext(instring, tmploc):
                    break

            if self_ignoreExpr_tryParse is not None:
                # advance past ignore expressions
                while 1:
                    try:
                        tmploc = self_ignoreExpr_tryParse(instring, tmploc)
                    except ParseBaseException:
                        break

            try:
                expr_parse(instring, tmploc, doActions=False, callPreParse=False)
            except (ParseException, IndexError):
                # no match, advance loc in string
                tmploc += 1
            else:
                # matched skipto expr, done
                break

        else:
            # ran off the end of the input string without matching skipto expr, fail
            raise _new_ParseException(instring, loc, self.errmsg, self)

        # build up return values
        loc = tmploc
        skiptext = instring[startloc:loc]
        skipresult = ParseResults(skiptext)

        if self.includeMatch:
            loc, mat = expr_parse(instring, loc, doActions, callPreParse=False)
            skipresult += mat

        return loc, skipresult

class Forward(ParseElementEnhance):
    """Forward declaration of an expression to be defined later -
    used for recursive grammars, such as algebraic infix notation.
    When the expression is known, it is assigned to the ``Forward``
    variable using the '<<' operator.

    Note: take care when assigning to ``Forward`` not to overlook
    precedence of operators.

    Specifically, '|' has a lower precedence than '<<', so that::

        fwdExpr << a | b | c

    will actually be evaluated as::

        (fwdExpr << a) | b | c

    thereby leaving b and c out as parseable alternatives.  It is recommended that you
    explicitly group the values inserted into the ``Forward``::

        fwdExpr << (a | b | c)

    Converting to use the '<<=' operator instead will avoid this problem.

    See :class:`ParseResults.pprint` for an example of a recursive
    parser created using ``Forward``.
    """
    def __init__(self, other=None):
        super(Forward, self).__init__(other, savelist=False)

    def __lshift__(self, other):
        if isinstance(other, basestring):
            other = self._literalStringClass(other)
        self.expr = other
        self.strRepr = None
        self.mayIndexError = self.expr.mayIndexError
        self.mayReturnEmpty = self.expr.mayReturnEmpty
        self.setWhitespaceChars(self.expr.whiteChars)
        self.skipWhitespace = self.expr.skipWhitespace
        self.saveAsList = self.expr.saveAsList
        self.ignoreExprs.extend(self.expr.ignoreExprs)
        return self

    def __ilshift__(self, other):
        return self << other

    def leaveWhitespace(self):
        self.skipWhitespace = False
        return self

    def streamline(self):
        if not self.streamlined:
            self.streamlined = True
            if self.expr is not None:
                # [CPYPARSING] memoize streamlining
                _streamline_children((self.expr,))
        return self

    def validate(self, validateTrace=None):
        if validateTrace is None:
            validateTrace = []

        if self not in validateTrace:
            tmp = validateTrace[:] + [self]
            if self.expr is not None:
                self.expr.validate(tmp)
        self.checkRecursion([])

    def __str__(self):
        if hasattr(self, "name"):
            return self.name
        if self.strRepr is not None:
            return self.strRepr

        # [CPYPARSING] return intermediate representation to avoid a massive performance hit
        self.strRepr = self.__class__.__name__ + ": ..."
        return self.strRepr

    def copy(self):
        if self.expr is not None:
            return super(Forward, self).copy()
        else:
            ret = Forward()
            ret <<= self
            return ret

    def _setResultsName(self, name, listAllMatches=False):
        if __diag__.warn_name_set_on_empty_Forward:
            if self.expr is None:
                warnings.warn("{0}: setting results name {0!r} on {1} expression "
                              "that has no contained expression".format("warn_name_set_on_empty_Forward",
                                                                        name,
                                                                        type(self).__name__),
                              stacklevel=3)

        return super(Forward, self)._setResultsName(name, listAllMatches)

# [CPYPARSING] streamline kinds for streamline memoization, keyed by the
#  tuple of streamline implementations in the MRO of an element's type
_streamline_kinds_by_chain = {
    (ParserElement.__dict__["streamline"],): 0,
    (ParseElementEnhance.__dict__["streamline"], ParserElement.__dict__["streamline"]): 1,
    (Forward.__dict__["streamline"], ParseElementEnhance.__dict__["streamline"], ParserElement.__dict__["streamline"]): 2,
    (ParseExpression.__dict__["streamline"], ParserElement.__dict__["streamline"]): 3,
    (Or.__dict__["streamline"], ParseExpression.__dict__["streamline"], ParserElement.__dict__["streamline"]): 3,
    (MatchFirst.__dict__["streamline"], ParseExpression.__dict__["streamline"], ParserElement.__dict__["streamline"]): 3,
    (Each.__dict__["streamline"], ParseExpression.__dict__["streamline"], ParserElement.__dict__["streamline"]): 3,
    (And.__dict__["streamline"], ParseExpression.__dict__["streamline"], ParserElement.__dict__["streamline"]): 4,
}


class TokenConverter(ParseElementEnhance):
    """
    Abstract subclass of :class:`ParseExpression`, for converting parsed results.
    """
    def __init__(self, expr, savelist=False):
        super(TokenConverter, self).__init__(expr)  # , savelist)
        self.saveAsList = False

class Combine(TokenConverter):
    """Converter to concatenate all matching tokens to a single string.
    By default, the matching patterns must also be contiguous in the
    input string; this can be disabled by specifying
    ``'adjacent=False'`` in the constructor.

    Example::

        real = Word(nums) + '.' + Word(nums)
        print(real.parseString('3.1416')) # -> ['3', '.', '1416']
        # will also erroneously match the following
        print(real.parseString('3. 1416')) # -> ['3', '.', '1416']

        real = Combine(Word(nums) + '.' + Word(nums))
        print(real.parseString('3.1416')) # -> ['3.1416']
        # no match when there are internal spaces
        print(real.parseString('3. 1416')) # -> Exception: Expected W:(0123...)
    """
    def __init__(self, expr, joinString="", adjacent=True):
        super(Combine, self).__init__(expr)
        # suppress whitespace-stripping in contained parse expressions, but re-enable it on the Combine itself
        if adjacent:
            self.leaveWhitespace()
        self.adjacent = adjacent
        self.skipWhitespace = True
        self.joinString = joinString
        self.callPreparse = True

    def ignore(self, other):
        if self.adjacent:
            ParserElement.ignore(self, other)
        else:
            super(Combine, self).ignore(other)
        return self

    def postParse(self, instring, loc, tokenlist):
        retToks = tokenlist.copy()
        del retToks[:]
        retToks += ParseResults(["".join(tokenlist._asStringList(self.joinString))], modal=self.modalResults)

        if self.resultsName and retToks.haskeys():
            return [retToks]
        else:
            return retToks

class Group(TokenConverter):
    """Converter to return the matched tokens as a list - useful for
    returning tokens of :class:`ZeroOrMore` and :class:`OneOrMore` expressions.

    Example::

        ident = Word(alphas)
        num = Word(nums)
        term = ident | num
        func = ident + Optional(delimitedList(term))
        print(func.parseString("fn a, b, 100"))  # -> ['fn', 'a', 'b', '100']

        func = ident + Group(Optional(delimitedList(term)))
        print(func.parseString("fn a, b, 100"))  # -> ['fn', ['a', 'b', '100']]
    """
    def __init__(self, expr):
        super(Group, self).__init__(expr)
        self.saveAsList = True

    def postParse(self, instring, loc, tokenlist):
        return [tokenlist]

class Dict(TokenConverter):
    """Converter to return a repetitive expression as a list, but also
    as a dictionary. Each element can also be referenced using the first
    token in the expression as its key. Useful for tabular report
    scraping when the first column can be used as a item key.

    Example::

        data_word = Word(alphas)
        label = data_word + FollowedBy(':')
        attr_expr = Group(label + Suppress(':') + OneOrMore(data_word).setParseAction(' '.join))

        text = "shape: SQUARE posn: upper left color: light blue texture: burlap"
        attr_expr = (label + Suppress(':') + OneOrMore(data_word, stopOn=label).setParseAction(' '.join))

        # print attributes as plain groups
        print(OneOrMore(attr_expr).parseString(text).dump())

        # instead of OneOrMore(expr), parse using Dict(OneOrMore(Group(expr))) - Dict will auto-assign names
        result = Dict(OneOrMore(Group(attr_expr))).parseString(text)
        print(result.dump())

        # access named fields as dict entries, or output as dict
        print(result['shape'])
        print(result.asDict())

    prints::

        ['shape', 'SQUARE', 'posn', 'upper left', 'color', 'light blue', 'texture', 'burlap']
        [['shape', 'SQUARE'], ['posn', 'upper left'], ['color', 'light blue'], ['texture', 'burlap']]
        - color: light blue
        - posn: upper left
        - shape: SQUARE
        - texture: burlap
        SQUARE
        {'color': 'light blue', 'posn': 'upper left', 'texture': 'burlap', 'shape': 'SQUARE'}

    See more examples at :class:`ParseResults` of accessing fields by results name.
    """
    def __init__(self, expr):
        super(Dict, self).__init__(expr)
        self.saveAsList = True

    def postParse(self, instring, loc, tokenlist):
        for i, tok in enumerate(tokenlist):
            if len(tok) == 0:
                continue
            ikey = tok[0]
            if isinstance(ikey, int):
                ikey = _ustr(tok[0]).strip()
            if len(tok) == 1:
                tokenlist[ikey] = _ParseResultsWithOffset("", i)
            elif len(tok) == 2 and not isinstance(tok[1], ParseResults):
                tokenlist[ikey] = _ParseResultsWithOffset(tok[1], i)
            else:
                dictvalue = tok.copy()  # ParseResults(i)
                del dictvalue[0]
                if len(dictvalue) != 1 or (isinstance(dictvalue, ParseResults) and dictvalue.haskeys()):
                    tokenlist[ikey] = _ParseResultsWithOffset(dictvalue, i)
                else:
                    tokenlist[ikey] = _ParseResultsWithOffset(dictvalue[0], i)

        if self.resultsName:
            return [tokenlist]
        else:
            return tokenlist


class Suppress(TokenConverter):
    """Converter for ignoring the results of a parsed expression.

    Example::

        source = "a, b, c,d"
        wd = Word(alphas)
        wd_list1 = wd + ZeroOrMore(',' + wd)
        print(wd_list1.parseString(source))

        # often, delimiters that are useful during parsing are just in the
        # way afterward - use Suppress to keep them out of the parsed output
        wd_list2 = wd + ZeroOrMore(Suppress(',') + wd)
        print(wd_list2.parseString(source))

    prints::

        ['a', ',', 'b', ',', 'c', ',', 'd']
        ['a', 'b', 'c', 'd']

    (See also :class:`delimitedList`.)
    """
    def postParse(self, instring, loc, tokenlist):
        return []

    def suppress(self):
        return self


# [CPYPARSING] only used for the elements that _parse_no_cache can't do (e.g. when debugging)
def _parse_no_cache_in_python(self, instring, loc, doActions=True, callPreParse=True):
    # [CPYPARSING] TRY, MATCH, FAIL are constants
    debugging = (self.debug)  # and doActions)

    if debugging or self.failAction:
        # ~ print ("Match", self, "at loc", loc, "(%d, %d)" % (lineno(loc, instring), col(loc, instring)))
        if self.debugActions[TRY]:
            self.debugActions[TRY](instring, loc, self)
        try:
            if callPreParse and self.callPreparse:
                preloc = self.preParse(instring, loc)
            else:
                preloc = loc
            tokensStart = preloc
            if self.mayIndexError or preloc >= len(instring):
                try:
                    loc, tokens = self.parseImpl(instring, preloc, doActions)
                except IndexError:
                    raise _new_ParseException(instring, len(instring), self.errmsg, self)
            else:
                loc, tokens = self.parseImpl(instring, preloc, doActions)
        except Exception as err:
            # ~ print ("Exception raised:", err)
            if self.debugActions[FAIL]:
                self.debugActions[FAIL](instring, tokensStart, self, err)
            if self.failAction:
                self.failAction(instring, tokensStart, self, err)
            raise
    else:
        if callPreParse and self.callPreparse:
            preloc = self.preParse(instring, loc)
        else:
            preloc = loc
        tokensStart = preloc
        if self.mayIndexError or preloc >= len(instring):
            try:
                loc, tokens = self.parseImpl(instring, preloc, doActions)
            except IndexError:
                raise _new_ParseException(instring, len(instring), self.errmsg, self)
        else:
            loc, tokens = self.parseImpl(instring, preloc, doActions)

    tokens = self.postParse(instring, loc, tokens)

    retTokens = ParseResults(tokens, self.resultsName, asList=self.saveAsList, modal=self.modalResults)
    if self.parseAction and (doActions or self.callDuringTry):
        if debugging:
            try:
                for fn in self.parseAction:
                    try:
                        tokens = fn(instring, tokensStart, retTokens)
                    except IndexError as parse_action_exc:
                        exc = ParseException("exception raised in parse action")
                        exc.__cause__ = parse_action_exc
                        raise exc

                    if tokens is not None and tokens is not retTokens:
                        retTokens = ParseResults(tokens,
                                                  self.resultsName,
                                                  asList=self.saveAsList and isinstance(tokens, (ParseResults, list)),
                                                  modal=self.modalResults)
            except Exception as err:
                # ~ print "Exception raised in user parse action:", err
                if self.debugActions[FAIL]:
                    self.debugActions[FAIL](instring, tokensStart, self, err)
                raise
        else:
            for fn in self.parseAction:
                try:
                    tokens = fn(instring, tokensStart, retTokens)
                except IndexError as parse_action_exc:
                    exc = ParseException("exception raised in parse action")
                    exc.__cause__ = parse_action_exc
                    raise exc

                if tokens is not None and tokens is not retTokens:
                    retTokens = ParseResults(tokens,
                                              self.resultsName,
                                              asList=self.saveAsList and isinstance(tokens, (ParseResults, list)),
                                              modal=self.modalResults)
    if debugging:
        # ~ print ("Matched", self, "->", retTokens.asList())
        if self.debugActions[MATCH]:
            self.debugActions[MATCH](instring, tokensStart, loc, self, retTokens)

    return loc, retTokens


# [CPYPARSING] the C-level parser: everything below does what ParserElement._parse and the parseImpl, preParse, and
#  postParse methods of the most common classes would do if they called each other from Python, but without creating or
#  catching an exception for each of the many parses that fail, without looking up attributes and methods in Python, and
#  without looking up or caching the parses that are faster to just do again. Anything overridden by a class or an
#  instance that cPyparsing didn't define is still called from Python (see _get_ready_to_parse).

cdef enum:
    # how ParserElement._parse caches parses
    _MODE_PYTHON = 0  # something replaced ParserElement._parse, so it has to be called from Python
    _MODE_NO_CACHE = 1
    _MODE_PACKRAT = 2
    _MODE_INCREMENTAL = 3

    # how to do an element's parseImpl
    _IMPL_NO_CACHE_IN_PYTHON = 1  # use _parse_no_cache_in_python instead of _parse_no_cache
    _IMPL_PYTHON = 2  # call its parseImpl method from Python
    _IMPL_CASELESS_LITERAL = 3  # the same, but _load_first_chars knows about it
    _IMPL_ENHANCE = 4
    _IMPL_FOLLOWED_BY = 5
    _IMPL_AND = 6
    _IMPL_MULTIPLE = 7
    _IMPL_ZERO_OR_MORE = 8
    _IMPL_OPTIONAL = 9
    _IMPL_NOT_ANY = 10
    _IMPL_MATCH_FIRST = 11
    _IMPL_ADAPTIVE_MATCH_FIRST = 12
    # (from here on, elements without any other elements in them; see _match_token)
    _IMPL_FIRST_TOKEN = 13
    _IMPL_EMPTY = 13
    _IMPL_STRING_END = 14
    _IMPL_SINGLE_CHAR = 15
    _IMPL_LITERAL = 16
    _IMPL_KEYWORD = 17
    _IMPL_FIRST_REGEX = 18
    _IMPL_REGEX = 18
    _IMPL_WORD_REGEX = 19
    _NUM_IMPLS = 20

    # how to do an element's postParse
    _POST_NONE = 0
    _POST_SUPPRESS = 1
    _POST_GROUP = 2
    _POST_PYTHON = 3

    # what kind of failure a parse that failed had (see _ParseState)
    _FAILED = 0  # what a ParseException with the given loc, msg, and element (and the string being parsed) would be
    _FAILED_PARSE_EXCEPTION = 1
    _FAILED_INDEX_ERROR = 2
    _FAILED_FATAL = 3
    _FAILED_OTHER = 4  # any other ParseBaseException

    # all of the _MODEs
    _NUM_MODES = 4

    # how many elements _fails_quickly looks through to get to a token
    _MAX_QUICK_DEPTH = 20

    # who else might have the tokens that a parse returned
    _TOKS_OWNED = 0  # nothing, so they can be cached and then used as _TOKS_CACHED, or changed
    _TOKS_CACHED = 1  # the cache, so they have to be copied before they're changed or given to anything else
    _TOKS_FOREIGN = 2  # whatever made them (or they contain themselves), so they have to be copied before they're cached

@cython.final
@cython.freelist(16)
@cython.auto_pickle(False)
cdef class _ParseState(object):
    """What the C-level parser needs to know during a call to it from Python, and the results of the latest parse in it."""
    cdef object instring
    cdef Py_ssize_t length
    # whether _cPyparsing_str_char works on instring, and there aren't any negative locs (which something written in Python
    #  could return), which it wouldn't work on
    cdef bint readable
    cdef int mode
    cdef void* stack_limit  # see _cPyparsing_get_stack_limit

    # if the latest parse returned tokens, where it ended and who else has them
    cdef Py_ssize_t loc
    cdef int toks_state
    # if the latest parse returned None, how it failed
    cdef int fail_kind
    cdef Py_ssize_t fail_loc
    cdef object fail_msg
    cdef object fail_elem
    cdef object fail_exc  # the exception, if fail_kind isn't _FAILED

    # the latest match of a Regex or _WordRegex, for not matching it again right after _fails_quickly does
    cdef object match
    cdef object match_elem
    cdef Py_ssize_t match_loc
    cdef Py_ssize_t match_end

    # everything below is reloaded after calling anything that could have changed it
    cdef bint stale
    cdef object cache
    cdef dict cache_dict  # the dict in cache, or None if it's not a dict but a subclass of dict
    cdef bint cache_is_unbounded  # whether setting something in the cache is just setting it in cache_dict
    cdef object packrat_context
    cdef Py_ssize_t hits
    cdef Py_ssize_t misses
    # a lower bound for the highest loc of any lookup in the packrat cache for instring (or -1), and the highest loc of
    #  any parse that wasn't worth caching (or -1) and what it was of, since the highest loc in the cache tells how far
    #  parsing got (see _cache_highest_loc)
    cdef Py_ssize_t highest_cached_loc
    cdef Py_ssize_t highest_uncached_loc
    cdef object highest_uncached_elem
    # the same as the attributes of ParserElement for incremental mode, but only for instring
    cdef object prefixes_and_suffixes
    cdef Py_ssize_t furthest_loc
    # the last line that _look_to_line_end looked at
    cdef Py_ssize_t line_start
    cdef Py_ssize_t line_end
    cdef bint cache_successes
    cdef bint hybrid_mode

    def __cinit__(self):
        _start_reading()

    def __dealloc__(self):
        _stop_reading()

cdef extern from *:
    """
    /* f(a, b, c) or f(a, b, c, d) if d isn't NULL */
    static PyObject *_cPyparsing_call(PyObject *f, PyObject *a, PyObject *b, PyObject *c, PyObject *d) {
    #if CYTHON_COMPILING_IN_CPYTHON && PY_VERSION_HEX >= 0x03090000
        PyObject *args[5];
        args[0] = NULL;
        args[1] = a;
        args[2] = b;
        args[3] = c;
        args[4] = d;
        return PyObject_Vectorcall(f, args + 1, (d ? 4 : 3) | PY_VECTORCALL_ARGUMENTS_OFFSET, NULL);
    #else
        return PyObject_CallFunctionObjArgs(f, a, b, c, d, NULL);
    #endif
    }
    /* new reference to the exception being raised, which is cleared, if it's an instance of a or b, or else NULL */
    static PyObject *_cPyparsing_take_exception(PyObject *a, PyObject *b) {
        PyObject *type = PyErr_Occurred();
        if (!type || (!PyErr_GivenExceptionMatches(type, a) && !PyErr_GivenExceptionMatches(type, b))) return NULL;
    #if PY_VERSION_HEX >= 0x030C0000
        return PyErr_GetRaisedException();
    #else
        {
            PyObject *value, *tb;
            PyErr_Fetch(&type, &value, &tb);
            PyErr_NormalizeException(&type, &value, &tb);
        #if PY_MAJOR_VERSION >= 3
            if (tb && value) PyException_SetTraceback(value, tb);
        #endif
            Py_XDECREF(type);
            Py_XDECREF(tb);
            return value;
        }
    #endif
    }
    /* propagate the exception being raised */
    static CYTHON_INLINE PyObject *_cPyparsing_propagate(void) {
        return NULL;
    }
    """
    PyObject* _cPyparsing_call(PyObject* f, PyObject* a, PyObject* b, PyObject* c, PyObject* d)
    PyObject* _cPyparsing_take_exception(object a, object b)
    object _cPyparsing_propagate()

cdef extern from *:
    """
    #if defined(__GNUC__) || defined(__clang__)
        #define _cPyparsing_get_stack_pointer() ((char *) __builtin_frame_address(0))
    #elif defined(_MSC_VER)
        #include <intrin.h>
        #define _cPyparsing_get_stack_pointer() ((char *) _AddressOfReturnAddress())
    #else
        #define _cPyparsing_NO_STACK_LIMIT
    #endif
    #if defined(_WIN32)
        #ifndef WIN32_LEAN_AND_MEAN
            #define WIN32_LEAN_AND_MEAN
        #endif
        #include <windows.h>
        #define _cPyparsing_THREAD_LOCAL __declspec(thread)
    #elif defined(__APPLE__) || defined(__GLIBC__)
        #include <pthread.h>
        #define _cPyparsing_THREAD_LOCAL __thread
        #if defined(__GLIBC__)
            /* (only declared with _GNU_SOURCE) */
            extern int pthread_getattr_np(pthread_t, pthread_attr_t *);
        #endif
    #else
        /* (musl only knows how much of the main thread's stack is being used, rather than how big it can get) */
        #define _cPyparsing_NO_STACK_LIMIT
    #endif
    #ifdef _cPyparsing_NO_STACK_LIMIT
        #define _cPyparsing_get_stack_limit(refresh) ((void *) 0)
        #define _cPyparsing_is_stack_used_up(limit) ((void)(limit), 0)
    #else
    /* how much of the stack has to be left to parse any deeper, which has to be enough for whatever that could call other
       than more of the C-level parser (at most this many bytes, and at most this fraction of the stack) */
    #define _cPyparsing_MAX_STACK_MARGIN (128 * 1024)
    #define _cPyparsing_MIN_MARGINS_PER_STACK 8
    /* get what the stack pointer of this thread can't go below, or NULL if we can't tell */
    static void *_cPyparsing_get_stack_limit(int refresh) {
        static _cPyparsing_THREAD_LOCAL int known = 0;
        static _cPyparsing_THREAD_LOCAL char *start = NULL;
        static _cPyparsing_THREAD_LOCAL char *end = NULL;
        char *pointer = _cPyparsing_get_stack_pointer();
        size_t margin;
        if (!known || refresh) {
    #if defined(_WIN32)
            /* (this is new in Windows 8, and older Pythons don't let the headers declare it) */
            typedef void (WINAPI *get_limits_t)(PULONG_PTR, PULONG_PTR);
            get_limits_t get_limits = (get_limits_t) GetProcAddress(GetModuleHandleA("kernel32.dll"), "GetCurrentThreadStackLimits");
            ULONG_PTR low = 0, high = 0;
            if (get_limits) get_limits(&low, &high);
            start = (char *) low;
            end = (char *) high;
    #elif defined(__APPLE__)
            end = (char *) pthread_get_stackaddr_np(pthread_self());
            start = end - pthread_get_stacksize_np(pthread_self());
    #else
            pthread_attr_t attr;
            void *address;
            size_t size;
            if (pthread_getattr_np(pthread_self(), &attr) == 0) {
                if (pthread_attr_getstack(&attr, &address, &size) == 0) {
                    start = (char *) address;
                    end = start + size;
                }
                pthread_attr_destroy(&attr);
            }
    #endif
            known = 1;
        }
        /* (something else, such as a library for coroutines, could have switched to another stack) */
        if (pointer < start || pointer >= end) return NULL;
        margin = (size_t)(end - start) / _cPyparsing_MIN_MARGINS_PER_STACK;
        if (margin > _cPyparsing_MAX_STACK_MARGIN) margin = _cPyparsing_MAX_STACK_MARGIN;
        return (void *)(start + margin);
    }
    static CYTHON_INLINE int _cPyparsing_is_stack_used_up(void **limit) {
        if (_cPyparsing_get_stack_pointer() >= (char *) *limit) return 0;
        /* (how big the main thread's stack can get could have been raised since we last checked) */
        *limit = _cPyparsing_get_stack_limit(1);
        return _cPyparsing_get_stack_pointer() < (char *) *limit;
    }
    #endif
    """
    void* _cPyparsing_get_stack_limit(int refresh) noexcept
    bint _cPyparsing_is_stack_used_up(void** limit) noexcept

def _can_check_stack():
    """Whether nesting too deeply raises an error rather than crashing, for testing."""
    return _cPyparsing_get_stack_limit(False) is not NULL

_RecursionError = RecursionError if system_version >= (3, 5) else RuntimeError

cdef _raise_stack_used_up():
    """Raise what Python raises for recursion that's too deep, since the C-level parser doesn't count as any to Python."""
    raise _RecursionError("maximum recursion depth exceeded while parsing")

_ParseElementEnhance_cls = ParseElementEnhance
_ErrorStop_cls = And._ErrorStop
_IndexError_cls = IndexError

# what parseImpl returns for no tokens
cdef list _no_tokens = []

# the (always _TOKS_CACHED) result of parsing no tokens, by saveAsList and then modalResults
cdef tuple _no_tokens_results = (
    (_new_ParseResults([], False, False), _new_ParseResults([], False, True)),
    (_new_ParseResults([], True, False), _new_ParseResults([], True, True)),
)

# what fail_loc is if the loc of the exception isn't an int, and what _pre_parse and _skip_ignorables return if they fail
cdef extern from *:
    Py_ssize_t _NO_LOC "PY_SSIZE_T_MIN"

# FAILURES

cdef inline object _fail(_ParseState st, Py_ssize_t loc, msg, elem):
    """Fail with what would be ParseException(st.instring, loc, msg, elem), returning None."""
    st.fail_kind = _FAILED
    st.fail_loc = loc
    st.fail_msg = msg
    st.fail_elem = elem
    if st.fail_exc is not None:
        st.fail_exc = None
    return None

cdef object _fail_with(_ParseState st, exc):
    """Fail with the given ParseBaseException or IndexError, returning None."""
    st.fail_exc = exc
    if isinstance(exc, _ParseException_cls):
        st.fail_kind = _FAILED_PARSE_EXCEPTION
        try:
            st.fail_loc = exc.loc
        except (TypeError, OverflowError):
            # (this only matters if anything uses its loc, which is what has to raise this)
            st.fail_loc = _NO_LOC
    elif isinstance(exc, _ParseFatalException_cls):
        st.fail_kind = _FAILED_FATAL
    elif isinstance(exc, _ParseBaseException_cls):
        st.fail_kind = _FAILED_OTHER
    else:
        st.fail_kind = _FAILED_INDEX_ERROR
    return None

cdef object _fail_from_python(_ParseState st):
    """Fail with the exception being raised, returning None, or propagate it if it isn't a kind of failure."""
    cdef PyObject* exc_ptr = _cPyparsing_take_exception(_ParseBaseException_cls, _IndexError_cls)
    if exc_ptr is NULL:
        return _cPyparsing_propagate()
    exc = <object>exc_ptr
    Py_XDECREF(exc_ptr)
    return _fail_with(st, exc)

cdef object _get_failure(_ParseState st):
    """Get the exception for how the latest parse failed."""
    if st.fail_kind == _FAILED:
        return _new_ParseException(st.instring, st.fail_loc, st.fail_msg, st.fail_elem)
    return st.fail_exc

cdef inline Py_ssize_t _get_fail_loc(_ParseState st) except? -1:
    """Get the loc of how the latest parse failed, if it failed with a ParseException."""
    if st.fail_loc == _NO_LOC:
        return int(st.fail_exc.loc)
    return st.fail_loc

cdef inline bint _failed_further(_ParseState st, Py_ssize_t max_loc) except -1:
    """Whether the latest parse failed after max_loc, if it failed with a ParseException."""
    if st.fail_loc == _NO_LOC:
        return st.fail_exc.loc > max_loc
    return st.fail_loc > max_loc

cdef inline bint _failed_nonfatally(_ParseState st):
    """Whether except (ParseException, IndexError) would catch how the latest parse failed."""
    return st.fail_kind <= _FAILED_INDEX_ERROR

# CALLING PYTHON

cdef inline _before_python(_ParseState st):
    """Get ready to call something that could look at or change what st keeps track of."""
    if st.mode == _MODE_INCREMENTAL and not st.stale:
        _ParserElement_cls._furthest_locs[st.instring] = st.furthest_loc
    elif st.mode == _MODE_PACKRAT and not st.stale:
        _cache_highest_loc(st)
    st.stale = True

# what _call_python returns if it failed
cdef object _call_failed = object()
# what's used for tokens that are None, since that's what's returned if parsing failed
cdef object _none_tokens = object()

cdef object _call_python(_ParseState st, func, Py_ssize_t loc, third_arg):
    """Get the result of func(st.instring, loc, third_arg), or _call_failed if it failed."""
    cdef PyObject* result_ptr
    cdef object loc_obj = loc
    result_ptr = _cPyparsing_call(<PyObject*>func, <PyObject*>st.instring, <PyObject*>loc_obj, <PyObject*>third_arg, NULL)
    if result_ptr is NULL:
        _fail_from_python(st)
        return _call_failed
    result = <object>result_ptr
    Py_XDECREF(result_ptr)
    return result

cdef object _unpack_python_result(_ParseState st, result):
    """Get the tokens from the (loc, tokens) that Python returned."""
    new_loc, toks = result
    st.loc = new_loc
    st.toks_state = _TOKS_FOREIGN
    return toks if toks is not None else _none_tokens

cdef object _parse_in_python(_ParseState st, elem, Py_ssize_t loc, bint do_actions, bint call_pre_parse):
    """Call elem._parse."""
    cdef PyObject* result_ptr
    cdef object do_actions_obj = do_actions
    cdef object call_pre_parse_obj = call_pre_parse
    _before_python(st)
    parse = elem._parse
    cdef object loc_obj = loc
    result_ptr = _cPyparsing_call(
        <PyObject*>parse,
        <PyObject*>st.instring,
        <PyObject*>loc_obj,
        <PyObject*>do_actions_obj,
        <PyObject*>call_pre_parse_obj,
    )
    if result_ptr is NULL:
        return _fail_from_python(st)
    result = <object>result_ptr
    Py_XDECREF(result_ptr)
    return _unpack_python_result(st, result)

# GETTING READY

# dicts mapping the methods that the C-level parser knows how to do to how to do them (see the end of this section)
cdef dict _parse_impls = {}
cdef dict _post_impls = {}

# the class that each _IMPL that looks at attributes in an element's __dict__ is for, and the names of those attributes
cdef dict _impl_attrs = {
    _IMPL_CASELESS_LITERAL: (CaselessLiteral, ("match",)),
    _IMPL_SINGLE_CHAR: (Literal, ("match", "matchLen", "firstMatchChar")),
    _IMPL_LITERAL: (Literal, ("match", "matchLen", "firstMatchChar")),
    _IMPL_KEYWORD: (Keyword, ("match", "matchLen", "firstMatchChar", "caseless")),
    _IMPL_REGEX: (Regex, ("re", "re_match", "reString", "flags")),
    _IMPL_WORD_REGEX: (_WordRegex, ("re", "re_match", "reString")),
}

cdef object _get_type_impls(cls):
    """Get (impl, post_impl, pre_impl, try_impl, parse_impl) for elements of the given class (see
    _ParserElementBase)."""
    parse_impl = _get_class_attr(cls, "_parse") is _ParserElement_cls.__dict__["_parse"]
    # (if a class attribute has the name of an attribute in _ParserElementBase, then that's what has to be used instead)
    if any(_get_class_attr(cls, name) is not _ParserElementBase.__dict__[name] for name in _element_slots):
        return _IMPL_NO_CACHE_IN_PYTHON, _POST_PYTHON, False, False, parse_impl
    impl = _parse_impls.get(_get_class_attr(cls, "parseImpl"), _IMPL_PYTHON)
    # (the same goes for the other attributes)
    if impl in _impl_attrs:
        impl_cls, names = _impl_attrs[impl]
        if any(_get_class_attr(cls, name) is not _get_class_attr(impl_cls, name) for name in names):
            impl = _IMPL_PYTHON
    return (
        impl,
        _post_impls.get(_get_class_attr(cls, "postParse"), _POST_PYTHON),
        (
            _get_class_attr(cls, "preParse") is _ParserElement_methods["preParse"]
            and _get_class_attr(cls, "_skipIgnorables") is _ParserElement_methods["_skipIgnorables"]
        ),
        (
            _get_class_attr(cls, "tryParse") is _ParserElement_methods["tryParse"]
            and _get_class_attr(cls, "canParseNext") is _ParserElement_methods["canParseNext"]
        ),
        parse_impl,
    )

cdef inline bint _is_ready(_ParserElementBase el):
    """Whether _get_ready_to_parse has been called on el and nothing that it looked at has changed since."""
    if el.ready_epoch != _ready_epoch:
        return False
    _after_check()
    return True

cdef int _get_ready_to_parse(_ParserElementBase el) except -1:
    """Set all the attributes of el that the C-level parser uses to know how to parse it."""
    cdef Py_ssize_t epoch = _ready_epoch
    cdef int impl, post_impl
    cdef bint pre_impl, try_impl, parse_impl
    cdef bint is_multiline = False
    cdef Py_UCS4 first_char = 0
    c_match = None
    cls = type(el)
    impls = _get_from_dict(_type_impls, cls)
    if impls is None:
        if len(_type_impls) >= _MAX_CLASSES:
            _forget_classes()
        _watch_class(cls)
        impls = _type_impls[cls] = _get_type_impls(cls)
    impl, post_impl, pre_impl, try_impl, parse_impl = impls
    # methods can be overridden on instances too
    elem_dict = el.__dict__
    if "_parse" in elem_dict:
        parse_impl = False
    if impl > _IMPL_PYTHON and "parseImpl" in elem_dict:
        impl = _IMPL_PYTHON
    if "postParse" in elem_dict:
        post_impl = _POST_PYTHON
    if "preParse" in elem_dict or "_skipIgnorables" in elem_dict:
        pre_impl = False
    if "tryParse" in elem_dict or "canParseNext" in elem_dict:
        try_impl = False
    # get the attributes for impl
    if impl == _IMPL_SINGLE_CHAR or impl == _IMPL_LITERAL or impl == _IMPL_KEYWORD:
        c_match = elem_dict.get("match")
        if (
            _cPyparsing_str_len(c_match) < 1
            or elem_dict.get("matchLen") != _cPyparsing_str_len(c_match)
            or elem_dict.get("firstMatchChar") != c_match[0]
            or impl == _IMPL_KEYWORD and elem_dict.get("caseless", True)
        ):
            c_match = None
            impl = _IMPL_PYTHON
        else:
            first_char = _cPyparsing_str_char(c_match, 0)
    elif impl == _IMPL_REGEX:
        is_multiline = bool(elem_dict.get("flags", 0) & re.MULTILINE)
    elif impl == _IMPL_MATCH_FIRST:
        if (<object>el).adaptive_mode or (<object>el).adaptive_usage is not None:
            impl = _IMPL_ADAPTIVE_MATCH_FIRST
    # (only strings can't have been changed since the last epoch)
    white_chars = _read(el.white_chars)
    if type(white_chars) is not str:
        white_chars = None
    # set everything at once, since other threads could be parsing el too
    _lock()
    el.impl = impl
    el.post_impl = post_impl
    el.pre_impl = pre_impl
    el.try_impl = try_impl
    el.parse_impl = parse_impl
    old_match = el.c_match
    el.c_match = c_match
    el.first_char = first_char
    old_re_match = el.re_match_method
    el.re_match_method = None  # (see _load_regex)
    el.is_multiline = is_multiline
    old_white_chars = el.white_chars
    el.white_chars = white_chars
    _before_publishing()
    el.ready_epoch = epoch
    _unlock()
    _keep_for_readers(old_match)
    _keep_for_readers(old_re_match)
    _keep_for_readers(old_white_chars)
    return 0

cdef object _load_regex(_ParserElementBase el):
    """Get the regex of a Regex or _WordRegex ready to match, which compiles it if it hasn't been yet, returning its
    match method."""
    cdef bint has_groupdict = bool(getattr((<object>el).re, "groupindex", True))
    re_match = (<object>el).re_match
    _lock()
    el.has_groupdict = has_groupdict
    old_re_match = el.re_match_method
    el.re_match_method = re_match
    _unlock()
    _keep_for_readers(old_re_match)
    return re_match

cdef _forget_ready():
    """Make every element get ready to parse again before it's next parsed, without assuming that its class hasn't changed."""
    _type_impls.clear()
    _start_new_epoch()

cdef extern from *:
    """
    /* a number that changes whenever the class or any of the classes it inherits from does, or 0 if we can't tell */
    static CYTHON_INLINE unsigned int _cPyparsing_get_class_version(PyObject *cls) {
    #if !CYTHON_COMPILING_IN_CPYTHON
        (void)cls;
        return 0;
    #else
      #if PY_VERSION_HEX < 0x030C0000
        if (!(((PyTypeObject *) cls)->tp_flags & Py_TPFLAGS_VALID_VERSION_TAG)) return 0;
      #endif
        return ((PyTypeObject *) cls)->tp_version_tag;
    #endif
    }
    """
    unsigned int _cPyparsing_get_class_version(object cls) noexcept

@cython.final
@cython.auto_pickle(False)
cdef class _WatchedClass(object):
    """What a class had for each of _c_level_methods the last time that _check_methods checked."""
    cdef object cls
    cdef unsigned int version
    cdef tuple mro
    cdef list methods

cdef _WatchedClass _look_at_class(cls):
    """Get a _WatchedClass for what cls currently has."""
    cdef _WatchedClass watched = _WatchedClass.__new__(_WatchedClass)
    watched.cls = cls
    # (this has to come before everything else, and, on newer Pythons, a class has no version until something is looked up in it)
    hasattr(cls, "_parse")
    watched.version = _cPyparsing_get_class_version(cls)
    watched.mro = cls.__mro__
    cls_dict = cls.__dict__
    watched.methods = [
        cls_dict.get(name) for name in _c_level_methods
        # (which _parse ParserElement has depends on what's enabled; see _get_mode)
        if cls is not _ParserElement_cls or name != "_parse"
    ]
    return watched

# a _WatchedClass for each class that any element that's been parsed inherits from, and the set of those classes
cdef list _watched_classes = []
cdef set _known_classes = set()

cdef _watch_class(cls):
    """Make _check_methods check cls and all the classes it inherits from."""
    for base in cls.__mro__:
        if base not in _known_classes:
            _known_classes.add(base)
            _watched_classes.append(_look_at_class(base))

cdef _forget_classes():
    """Stop checking the classes that _watch_class was called on, other than cPyparsing's."""
    global _watched_classes
    cdef list classes = []
    cdef _WatchedClass watched
    for watched in _watched_classes:
        if watched.cls in _own_classes:
            classes.append(watched)
        else:
            _known_classes.discard(watched.cls)
    _lock()
    old_classes = _watched_classes
    _watched_classes = classes
    _unlock()
    _keep_for_readers(old_classes)
    _forget_ready()

cdef _check_methods():
    """Notice if anything has replaced (e.g. wrapped) any of the methods that the C-level parser replaces or looks for."""
    cdef Py_ssize_t i, j
    cdef unsigned int version
    cdef bint changed = False
    cdef _WatchedClass old, new
    _lock()
    cdef list classes = _watched_classes
    _unlock()
    # (this is done for every parse, so it has to be fast if nothing has changed)
    for i in range(len(classes)):
        old = <_WatchedClass>classes[i]
        version = _cPyparsing_get_class_version(old.cls)
        if version != 0 and version == old.version:
            continue
        new = _look_at_class(old.cls)
        classes[i] = new
        if new.mro is not old.mro:
            changed = True
        for j in range(len(new.methods)):
            if new.methods[j] is not old.methods[j]:
                changed = True
    if changed:
        _forget_ready()

# the methods that the C-level parser replaces, and (the names of the methods that) it calls if they're overridden
_c_level_methods = ("_parse", "parseImpl", "preParse", "_skipIgnorables", "postParse", "tryParse", "canParseNext")
_ParserElement_methods = {name: ParserElement.__dict__[name] for name in _c_level_methods}
_parse_impls.update({
    ParserElement.__dict__["parseImpl"]: _IMPL_EMPTY,
    StringEnd.__dict__["parseImpl"]: _IMPL_STRING_END,
    _SingleCharLiteral.__dict__["parseImpl"]: _IMPL_SINGLE_CHAR,
    Literal.__dict__["parseImpl"]: _IMPL_LITERAL,
    CaselessLiteral.__dict__["parseImpl"]: _IMPL_CASELESS_LITERAL,
    Keyword.__dict__["parseImpl"]: _IMPL_KEYWORD,
    Regex.__dict__["parseImpl"]: _IMPL_REGEX,
    _WordRegex.__dict__["parseImpl"]: _IMPL_WORD_REGEX,
    ParseElementEnhance.__dict__["parseImpl"]: _IMPL_ENHANCE,
    FollowedBy.__dict__["parseImpl"]: _IMPL_FOLLOWED_BY,
    NotAny.__dict__["parseImpl"]: _IMPL_NOT_ANY,
    And.__dict__["parseImpl"]: _IMPL_AND,
    MatchFirst.__dict__["parseImpl"]: _IMPL_MATCH_FIRST,
    _MultipleMatch.__dict__["parseImpl"]: _IMPL_MULTIPLE,
    ZeroOrMore.__dict__["parseImpl"]: _IMPL_ZERO_OR_MORE,
    Optional.__dict__["parseImpl"]: _IMPL_OPTIONAL,
})
_post_impls.update({
    ParserElement.__dict__["postParse"]: _POST_NONE,
    Suppress.__dict__["postParse"]: _POST_SUPPRESS,
    Group.__dict__["postParse"]: _POST_GROUP,
})
_parseNoCache_func = ParserElement.__dict__["_parseNoCache"]
_parseCache_func = ParserElement.__dict__["_parseCache"]
_parseIncremental_func = ParserElement.__dict__["_parseIncremental"]
_Optional_not_matched = Optional._Optional__optionalNotMatched

# (since things written in Python can call these methods without the C-level parser having gotten anything ready)
for _cls in (_WordRegex, _SingleCharLiteral, CaselessLiteral, Keyword, StringEnd, Regex, And, MatchFirst, FollowedBy, NotAny, OneOrMore, Optional, Forward, Group, Suppress):
    _watch_class(_cls)
cdef frozenset _own_classes = frozenset(_known_classes)

# STATE

cdef inline int _get_mode():
    """Get which _MODE ParserElement._parse is currently."""
    parse = _ParserElement_cls._parse
    if not PY_3:
        parse = parse.__func__
    if parse is _parseCache_func:
        return _MODE_PACKRAT
    if parse is _parseIncremental_func:
        return _MODE_INCREMENTAL
    if parse is _parseNoCache_func:
        return _MODE_NO_CACHE
    return _MODE_PYTHON

cdef _ParseState _new_state(instring, Py_ssize_t loc):
    """Get the state for a call from Python that starts parsing instring at loc."""
    cdef _ParseState st = _ParseState.__new__(_ParseState)
    st.instring = instring
    st.stack_limit = _cPyparsing_get_stack_limit(False)
    if _cPyparsing_is_stack_used_up(&st.stack_limit):
        _raise_stack_used_up()
    st.length = _cPyparsing_str_len(instring)
    st.readable = st.length >= 0 and loc >= 0
    if st.length < 0:
        st.length = len(instring)
    st.mode = _get_mode()
    st.match_loc = -1
    st.line_start = -1
    st.line_end = -1
    st.stale = True
    return st

cdef _reload(_ParseState st):
    """Get everything in st that could have changed."""
    st.stale = False
    st.highest_cached_loc = -1
    st.highest_uncached_loc = -1
    cache = _ParserElement_cls.packrat_cache
    st.cache = cache
    st.cache_dict = cache.cache if type(cache.cache) is dict else None
    st.cache_is_unbounded = st.cache_dict is not None and type(cache) is _UnboundedCache_cls and _UnboundedCache_cls.set is _UnboundedCache_set
    st.packrat_context = _ParserElement_cls.packrat_context
    if st.mode == _MODE_INCREMENTAL:
        _reload_incremental(st)

cdef inline object _get_from_cache(_ParseState st, lookup):
    """Get what lookup is in the cache, or None if it isn't."""
    # [CPYPARSING] direct cache.cache.get instead of cache.get
    if st.cache_dict is not None:
        return _get_from_dict(st.cache_dict, lookup)
    return st.cache.cache.get(lookup)

cdef inline _set_in_cache(_ParseState st, lookup, value):
    """Set lookup to value in the cache."""
    if st.cache_is_unbounded:
        st.cache_dict[lookup] = value
    else:
        st.cache.set(lookup, value)

cdef _cache_highest_loc(_ParseState st):
    """Make sure that the highest loc in the packrat cache is the highest loc that anything was parsed at."""
    if st.highest_uncached_loc > st.highest_cached_loc:
        # (with -1 for the bools, no parse will ever look this up)
        _set_in_cache(st, (st.highest_uncached_elem, st.instring, st.highest_uncached_loc, -1, st.packrat_context), "")
        st.highest_cached_loc = st.highest_uncached_loc

cdef _finish(_ParseState st):
    """Record what st kept track of once a call from Python is done."""
    if st.hits or st.misses:
        stats = _ParserElement_cls.packrat_cache_stats
        stats[0] += st.hits  # HIT
        stats[1] += st.misses  # MISS
    if st.stale:
        return
    if st.mode == _MODE_PACKRAT:
        _cache_highest_loc(st)
    elif st.mode == _MODE_INCREMENTAL:
        _ParserElement_cls._furthest_locs[st.instring] = st.furthest_loc

# TOKENS

cdef object _make_results(_ParseState st, _ParserElementBase el, toks):
    """Turn what parseImpl or postParse returned into ParseResults."""
    name = el.c_resultsName
    if name is None:
        if toks is _no_tokens:
            if type(el.saveAsList) is bool and type(el.modalResults) is bool:
                st.toks_state = _TOKS_CACHED
                return (<tuple>_no_tokens_results[1 if el.saveAsList is True else 0])[1 if el.modalResults is True else 0]
            st.toks_state = _TOKS_OWNED
            return _new_ParseResults([], el.saveAsList, el.modalResults)
        # ParseResults(toks) with no name just returns toks when toks is an already-initialized ParseResults
        if type(toks) is _ParseResults_cls and not (<_ParseResultsBase>toks)._ParseResults__doinit:
            return toks
        if type(toks) is list:
            st.toks_state = _TOKS_OWNED
            return _new_ParseResults((<list>toks)[:], el.saveAsList, el.modalResults)
        if type(toks) is str:
            st.toks_state = _TOKS_OWNED
            return _new_ParseResults([toks], el.saveAsList, el.modalResults)
    elif toks is _no_tokens:
        toks = []
    # (giving ParseResults a name changes them, and returns them rather than a copy)
    if isinstance(toks, _ParseResultsBase):
        if st.toks_state == _TOKS_CACHED:
            toks = _copy_ParseResults(toks)
            st.toks_state = _TOKS_OWNED
        # (if they're empty, the name can be given to the ParseResults themselves, and then what's added to them later
        #  shows up in what has the name too)
        if not (<_ParseResultsBase>toks)._ParseResults__toklist:
            st.toks_state = _TOKS_FOREIGN
    else:
        st.toks_state = _TOKS_OWNED
    return _ParseResults_cls(toks, name, asList=el.saveAsList, modal=el.modalResults)

cdef object _run_actions(_ParseState st, _ParserElementBase el, Py_ssize_t start_loc, toks):
    """Run the parse actions of el on toks, returning the resulting tokens, or None if any of them failed."""
    cdef Py_ssize_t end_loc = st.loc
    cdef PyObject* result_ptr
    if st.toks_state == _TOKS_CACHED:
        toks = _copy_ParseResults(toks)
    _before_python(st)
    cdef object start_loc_obj = start_loc
    for fn in _get_list(el.c_parseAction):
        # (any of the actions could keep what they're given)
        st.toks_state = _TOKS_FOREIGN
        result_ptr = _cPyparsing_call(<PyObject*>fn, <PyObject*>st.instring, <PyObject*>start_loc_obj, <PyObject*>toks, NULL)
        if result_ptr is NULL:
            _fail_from_python(st)
            if st.fail_kind == _FAILED_INDEX_ERROR:
                exc = ParseException("exception raised in parse action")
                exc.__cause__ = st.fail_exc
                _fail_with(st, exc)
            return None
        result = <object>result_ptr
        Py_XDECREF(result_ptr)
        if result is not None and result is not toks:
            if el.c_resultsName is None and not isinstance(result, (_ParseResultsBase, list, _generatorType)):
                toks = _new_ParseResults([result], False, el.modalResults)
                st.toks_state = _TOKS_OWNED
            else:
                st.toks_state = _TOKS_FOREIGN if isinstance(result, _ParseResultsBase) else _TOKS_OWNED
                toks = _ParseResults_cls(
                    result,
                    el.c_resultsName,
                    asList=el.saveAsList and isinstance(result, (_ParseResultsBase, list)),
                    modal=el.modalResults,
                )
    st.loc = end_loc
    return toks

# PREPARSE

cdef bint _load_white_chars(_ParserElementBase el) except -1:
    """Turn el.c_whiteChars into bits, returning whether that worked, which it does if they're all ASCII, and can't change
    without a new epoch starting."""
    cdef long c  # (Cython would do arithmetic on a Py_UCS4 with Python strs)
    cdef unsigned long long low = 0
    cdef unsigned long long high = 0
    white_chars = el.c_whiteChars
    if not _can_rely_on(white_chars):
        return False
    for char in white_chars:
        if _cPyparsing_str_len(char) != 1:
            return False
        c = <long>_cPyparsing_str_char(char, 0)
        if c < 64:
            low |= (<unsigned long long>1) << c
        elif c < 128:
            high |= (<unsigned long long>1) << (c - 64)
        else:
            return False
    _lock()
    old_white_chars = el.white_chars
    el.low_white_chars = low
    el.high_white_chars = high
    _before_publishing()
    el.white_chars = white_chars
    _unlock()
    _keep_for_readers(old_white_chars)
    return True

cdef inline Py_ssize_t _skip_white_chars(_ParseState st, _ParserElementBase el, Py_ssize_t loc) except? -1:
    """Get where the first character at or after loc that isn't in el.c_whiteChars is."""
    cdef long c
    if el.c_whiteChars is not el.white_chars and not _load_white_chars(el):
        return _skip_whitespace(st.instring, loc, el.c_whiteChars)
    _after_check()
    while loc < st.length:
        c = <long>_cPyparsing_str_char(st.instring, loc)
        if c < 64:
            if not (el.low_white_chars >> c) & 1:
                break
        elif c >= 128 or not (el.high_white_chars >> (c - 64)) & 1:
            break
        loc += 1
    return loc

cdef Py_ssize_t _pre_parse_in_python(_ParseState st, _ParserElementBase el, Py_ssize_t loc) except? -1:
    """Get what el.preParse(st.instring, loc) returns, or _NO_LOC if it failed."""
    _before_python(st)
    try:
        loc = (<object>el).preParse(st.instring, loc)
    except (_ParseBaseException_cls, _IndexError_cls) as exc:
        _fail_with(st, exc)
        return _NO_LOC
    if loc < 0:
        st.readable = False
    return loc

# PARSEIMPL

cdef Py_ssize_t _match_token(_ParseState st, _ParserElementBase el, Py_ssize_t loc) except -2:
    """Get where the token that el matches at loc ends, or -1 if it doesn't match there."""
    cdef Py_ssize_t i, end, match_len
    cdef int impl = el.impl
    if st.stale and st.mode == _MODE_INCREMENTAL:
        _reload(st)
    if impl == _IMPL_SINGLE_CHAR:
        # (an IndexError would mean failing at the end of the string)
        if loc >= st.length:
            _fail(st, st.length, el.c_errmsg, el)
            return -1
        if _cPyparsing_str_char(st.instring, loc) == el.first_char:
            return loc + 1
    elif impl == _IMPL_LITERAL or impl == _IMPL_KEYWORD:
        if loc >= st.length:
            _fail(st, st.length, el.c_errmsg, el)
            return -1
        match = _read(el.c_match)
        match_len = _cPyparsing_str_len(match)
        end = loc + match_len
        if _cPyparsing_str_char(st.instring, loc) == el.first_char and end <= st.length:
            i = 1
            while i < match_len and _cPyparsing_str_char(st.instring, loc + i) == _cPyparsing_str_char(match, i):
                i += 1
            if i == match_len and (
                impl == _IMPL_LITERAL
                or (
                    (end >= st.length or st.instring[end] not in (<object>el).identChars)
                    and (loc == 0 or st.instring[loc - 1] not in (<object>el).identChars)
                )
            ):
                return end
        if st.mode == _MODE_INCREMENTAL and end > st.furthest_loc:
            st.furthest_loc = end
    elif impl == _IMPL_REGEX or impl == _IMPL_WORD_REGEX:
        if st.match_elem is el and st.match_loc == loc:
            end = st.match_end
        else:
            re_match = el.re_match_method
            if re_match is None:
                re_match = _load_regex(el)
            match = re_match(st.instring, loc)
            if match:
                end = match.end()
                st.match = match
                st.match_elem = el
                st.match_loc = loc
                st.match_end = end
            else:
                end = -1
        if st.mode == _MODE_INCREMENTAL:
            _look_to_line_end(st, el, loc if end < 0 else end)
        if end >= 0:
            return end
    elif impl == _IMPL_EMPTY:
        return loc
    elif impl == _IMPL_STRING_END:
        if loc >= st.length:
            return loc + 1 if loc == st.length else loc
    _fail(st, loc, el.c_errmsg, el)
    return -1

cdef object _parse_token(_ParseState st, _ParserElementBase el, Py_ssize_t loc, bint do_actions):
    """Do el.parseImpl for an element that _match_token matches."""
    cdef int impl = el.impl
    cdef Py_ssize_t end = _match_token(st, el, loc)
    if end < 0:
        return None
    st.loc = end
    st.toks_state = _TOKS_OWNED
    if impl == _IMPL_EMPTY or impl == _IMPL_STRING_END:
        return _no_tokens
    if impl == _IMPL_REGEX:
        toks = _new_ParseResults([st.match.group()], True, True)
        if el.has_groupdict:
            for k, v in st.match.groupdict().items():
                toks[k] = v
        return toks
    if impl == _IMPL_WORD_REGEX:
        return st.match.group()
    return _read(el.c_match)

cdef object _add_to_results(_ParseState st, int* results_state, results, toks):
    """Get results with toks added to the end, where results_state is who else might have results, and st.toks_state is
    who else might have toks."""
    if not _has_tokens(toks if toks is not _none_tokens else None):
        return results
    if (
        type(results) is _ParseResults_cls
        and type(toks) is _ParseResults_cls
        and not (<_ParseResultsBase>results)._ParseResults__toklist
        and not (<_ParseResultsBase>results).c_tokdict
        and not (<_ParseResultsBase>results).c_accum_names
        and (<_ParseResultsBase>results).c_name is None
        and (<_ParseResultsBase>results).c_parent is None
        and not (<_ParseResultsBase>toks).c_tokdict
        and (<_ParseResultsBase>toks).c_name is None
        and (<_ParseResultsBase>toks).c_parent is None
        # (if an action could have kept either of them, then it has to be able to tell which one was changed)
        and results_state[0] != _TOKS_FOREIGN
        and st.toks_state != _TOKS_FOREIGN
    ):
        results_state[0] = st.toks_state
        return toks
    if results_state[0] == _TOKS_CACHED:
        results = _copy_ParseResults(results)
        results_state[0] = _TOKS_OWNED
    return _iadd_tokens(results, toks)

cdef object _parse_and(_ParseState st, _ParserElementBase el, Py_ssize_t loc, bint do_actions):
    """Do And.parseImpl."""
    cdef Py_ssize_t i = 1
    cdef int results_state
    cdef bint error_stop = False
    cdef list exprs = _get_exprs(el)
    if not exprs:
        return _fail_with(st, IndexError("list index out of range"))
    # pass False for call_pre_parse for the first element, since we already
    # pre-parsed the string as part of our And pre-parsing
    results = _parse_elem(st, exprs[0], loc, do_actions, False)
    if results is None:
        return None
    results_state = st.toks_state
    while i < len(exprs):
        e = exprs[i]
        i += 1
        if isinstance(e, _ErrorStop_cls):
            error_stop = True
            continue
        toks = _parse_elem(st, e, st.loc, do_actions, True)
        if toks is None:
            if error_stop:
                if st.fail_kind == _FAILED_INDEX_ERROR:
                    _fail_with(st, ParseSyntaxException(st.instring, st.length, _get_errmsg(el), el))
                elif not (st.fail_kind == _FAILED_FATAL and isinstance(st.fail_exc, ParseSyntaxException)):
                    _fail_with(st, ParseSyntaxException._from_exception(_get_failure(st)))
            return None
        results = _add_to_results(st, &results_state, results, toks)
    st.toks_state = results_state
    return results

cdef object _parse_match_first(_ParseState st, _ParserElementBase el, Py_ssize_t loc, bint do_actions):
    """Do MatchFirst.parseImpl when it isn't in adaptive mode (and never has been)."""
    cdef Py_ssize_t i = 0
    cdef Py_ssize_t max_loc = -1
    max_exc = None
    max_elem = None
    cdef list exprs = _get_exprs(el)
    while i < len(exprs):
        e = exprs[i]
        i += 1
        toks = _parse_elem(st, e, loc, do_actions, True)
        if toks is not None:
            return toks
        if st.fail_kind <= _FAILED_PARSE_EXCEPTION:
            if _failed_further(st, max_loc):
                max_loc = _get_fail_loc(st)
                max_exc = st.fail_exc
                max_elem = st.fail_elem
        elif st.fail_kind == _FAILED_INDEX_ERROR:
            if st.length > max_loc:
                max_loc = st.length
                max_exc = None
                max_elem = el
        else:
            return None
    return _fail_with_furthest(st, el, loc, max_loc, max_exc, max_elem)

cdef _swap_with_next(items, Py_ssize_t i):
    """Swap items[i] and items[i + 1] all at once, since if other threads were swapping them too, one could get lost."""
    _lock()
    try:
        items[i], items[i + 1] = items[i + 1], items[i]
    finally:
        _unlock()

cdef object _parse_adaptive_match_first(_ParseState st, _ParserElementBase el, Py_ssize_t loc, bint do_actions):
    """Do MatchFirst.parseImpl when it's in adaptive mode (or has been)."""
    cdef Py_ssize_t i, ind
    cdef Py_ssize_t max_loc = -1
    cdef bint outer_using_expr_order
    max_exc = None
    max_elem = None
    elem = <object>el
    cdef list exprs = _get_exprs(el)
    adaptive_mode = elem.adaptive_mode
    expr_order = elem.expr_order
    adaptive_usage = elem.adaptive_usage
    if adaptive_mode:
        if expr_order is None:
            elem.expr_order = expr_order = list(range(len(exprs)))
        elif len(expr_order) < len(exprs):
            expr_order += list(range(len(expr_order), len(exprs)))
        if adaptive_usage is None:
            adaptive_usage = [0] * len(exprs)
            # (without making it have to get ready again)
            _cPyparsing_generic_setattr(elem, "adaptive_usage", adaptive_usage)
    else:
        expr_order = range(len(exprs))
    if adaptive_usage is not None and len(adaptive_usage) < len(exprs):
        adaptive_usage += [0] * (len(exprs) - len(adaptive_usage))

    outer_using_expr_order = el.using_expr_order
    el.using_expr_order = True
    try:
        i = 0
        while i < len(expr_order):
            ind = expr_order[i]
            i += 1
            if ind >= len(exprs):
                if elem.allow_unused_expr_order:
                    continue
                return _fail_with(st, IndexError("list index out of range"))
            e = exprs[ind]
            toks = _parse_elem(st, e, loc, do_actions, True)
            if toks is not None:
                if adaptive_usage is not None:
                    adaptive_usage[ind] += elem.usage_weight
                if adaptive_mode and i > 1 and not outer_using_expr_order:
                    usage = adaptive_usage[ind]
                    check_rate = elem.adaptive_usage_check_rate
                    if (
                        (
                            not check_rate
                            or usage < check_rate
                            or usage % check_rate == 0
                        )
                        and usage > adaptive_usage[expr_order[i - 2]]
                    ):
                        _swap_with_next(expr_order, i - 2)
                return toks
            if st.fail_kind <= _FAILED_PARSE_EXCEPTION:
                if _failed_further(st, max_loc):
                    max_loc = _get_fail_loc(st)
                    max_exc = st.fail_exc
                    max_elem = st.fail_elem
            elif st.fail_kind == _FAILED_INDEX_ERROR:
                if st.length > max_loc:
                    max_loc = st.length
                    max_exc = None
                    max_elem = el
            else:
                return None
    finally:
        el.using_expr_order = outer_using_expr_order
    return _fail_with_furthest(st, el, loc, max_loc, max_exc, max_elem)

cdef object _fail_with_furthest(_ParseState st, _ParserElementBase el, Py_ssize_t loc, Py_ssize_t max_loc, max_exc, max_elem):
    """Fail with the failure of whichever alternative in the MatchFirst el at loc made it the furthest."""
    if max_loc < 0:
        return _fail(st, loc, "no defined alternatives to match", el)
    if max_exc is not None:
        max_exc.msg = _get_errmsg(el)
        return _fail_with(st, max_exc)
    return _fail(st, max_loc, _get_errmsg(el), max_elem)

cdef object _parse_enhance(_ParseState st, _ParserElementBase el, Py_ssize_t loc, bint do_actions):
    """Do ParseElementEnhance.parseImpl."""
    expr = _get_expr(el)
    if expr is None:
        return _fail_with(st, _new_ParseException("", loc, _get_errmsg(el), el))
    return _parse_elem(st, expr, loc, do_actions, False)

cdef object _parse_followed_by(_ParseState st, _ParserElementBase el, Py_ssize_t loc, bint do_actions):
    """Do FollowedBy.parseImpl."""
    cdef _ParseResultsBase ret
    toks = _parse_elem(st, _get_expr(el), loc, do_actions, True)
    if toks is None:
        return None
    st.loc = loc
    if type(toks) is _ParseResults_cls and st.toks_state != _TOKS_FOREIGN:
        if st.toks_state == _TOKS_CACHED and not (<_ParseResultsBase>toks)._ParseResults__toklist:
            return toks
        if not (<_ParseResultsBase>toks).c_tokdict:
            ret = _new_ParseResults([], (<_ParseResultsBase>toks)._ParseResults__asList, (<_ParseResultsBase>toks)._ParseResults__modal)
            _lock()
            ret.c_name = (<_ParseResultsBase>toks).c_name
            ret.c_parent = (<_ParseResultsBase>toks).c_parent
            _unlock()
            if (<_ParseResultsBase>toks).c_accum_names:
                ret.c_accum_names = (<_ParseResultsBase>toks).c_accum_names.copy()
            st.toks_state = _TOKS_OWNED
            return ret
    if st.toks_state == _TOKS_CACHED:
        toks = _copy_ParseResults(toks)
        st.toks_state = _TOKS_OWNED
    if toks is _none_tokens:
        toks = None
    del toks[:]
    return toks

cdef bint _can_parse_next(_ParseState st, elem, Py_ssize_t loc) except -1:
    """Get whether elem.tryParse(st.instring, loc) would succeed, or fail with what it would raise."""
    cdef _ParserElementBase el
    if isinstance(elem, _ParserElementBase):
        el = elem
        if not _is_ready(el):
            _get_ready_to_parse(el)
        if el.try_impl:
            if _parse_elem(st, el, loc, False, True) is not None:
                return True
            if st.fail_kind == _FAILED_FATAL:
                _fail(st, loc, _get_errmsg(el), el)
            return False
    _before_python(st)
    try:
        elem.tryParse(st.instring, loc)
    except (_ParseBaseException_cls, _IndexError_cls) as exc:
        _fail_with(st, exc)
        return False
    return True

cdef object _parse_not_any(_ParseState st, _ParserElementBase el, Py_ssize_t loc, bint do_actions):
    """Do NotAny.parseImpl."""
    if _can_parse_next(st, _get_expr(el), loc):
        return _fail(st, loc, _get_errmsg(el), el)
    if not _failed_nonfatally(st):
        return None
    st.loc = loc
    return _no_tokens

cdef object _parse_multiple(_ParseState st, _ParserElementBase el, Py_ssize_t loc, bint do_actions):
    """Do _MultipleMatch.parseImpl."""
    cdef int results_state
    cdef Py_ssize_t next_loc
    cdef bint ignores = bool(_get_ignore_exprs(el))
    expr = _get_expr(el)
    not_ender = (<object>el).not_ender
    # must be at least one (but first see if we are the stopOn sentinel;
    # if so, fail)
    if not_ender is not None and not _can_parse_next(st, not_ender, loc):
        return None
    results = _parse_elem(st, expr, loc, do_actions, False)
    if results is None:
        return None
    results_state = st.toks_state
    while True:
        loc = st.loc
        if not_ender is not None and not _can_parse_next(st, not_ender, loc):
            break
        next_loc = loc
        if ignores:
            next_loc = _skip_ignorables(st, el, loc)
            if next_loc == _NO_LOC:
                break
        toks = _parse_elem(st, expr, next_loc, do_actions, True)
        if toks is None:
            break
        results = _add_to_results(st, &results_state, results, toks)
    if not _failed_nonfatally(st):
        return None
    st.loc = loc
    st.toks_state = results_state
    return results

cdef Py_ssize_t _skip_ignorables(_ParseState st, _ParserElementBase el, Py_ssize_t loc) except? -1:
    """Get what el._skipIgnorables(st.instring, loc) would return, or _NO_LOC if it failed."""
    _before_python(st)
    try:
        return (<object>el)._skipIgnorables(st.instring, loc)
    except (_ParseBaseException_cls, _IndexError_cls) as exc:
        _fail_with(st, exc)
        return _NO_LOC

cdef object _parse_optional(_ParseState st, _ParserElementBase el, Py_ssize_t loc, bint do_actions):
    """Do Optional.parseImpl."""
    expr = _get_expr(el)
    toks = _parse_elem(st, expr, loc, do_actions, False)
    if toks is None:
        if not _failed_nonfatally(st):
            return None
        st.loc = loc
        st.toks_state = _TOKS_OWNED
        default = (<object>el).defaultValue
        if default is _Optional_not_matched:
            return _no_tokens
        toks = [default]
        if expr.resultsName:
            toks = ParseResults(toks)
            toks[expr.resultsName] = default
    return toks

cdef object _parse_zero_or_more(_ParseState st, _ParserElementBase el, Py_ssize_t loc, bint do_actions):
    """Do ZeroOrMore.parseImpl."""
    toks = _parse_multiple(st, el, loc, do_actions)
    if toks is None and _failed_nonfatally(st):
        st.loc = loc
        return _no_tokens
    return toks

cdef object _parse_impl_in_python(_ParseState st, _ParserElementBase el, Py_ssize_t loc, bint do_actions):
    """Do el.parseImpl by calling it from Python."""
    _before_python(st)
    result = _call_python(st, (<object>el).parseImpl, loc, True if do_actions else False)
    if result is _call_failed:
        return None
    return _unpack_python_result(st, result)

# the function for each _IMPL, which gets the tokens that el.parseImpl(st.instring, loc, do_actions) would return, with
#  where it ended in st.loc, or None if it failed (calling them through this keeps C compilers from inlining them, which
#  would make everything that parses nested elements take more of the stack)
cdef object (*_impl_functions[_NUM_IMPLS])(_ParseState, _ParserElementBase, Py_ssize_t, bint)
for _impl in range(_NUM_IMPLS):
    _impl_functions[<int>_impl] = _parse_token if <int>_impl >= _IMPL_FIRST_TOKEN else _parse_impl_in_python
_impl_functions[<int>_IMPL_ENHANCE] = _parse_enhance
_impl_functions[<int>_IMPL_FOLLOWED_BY] = _parse_followed_by
_impl_functions[<int>_IMPL_AND] = _parse_and
_impl_functions[<int>_IMPL_MULTIPLE] = _parse_multiple
_impl_functions[<int>_IMPL_ZERO_OR_MORE] = _parse_zero_or_more
_impl_functions[<int>_IMPL_OPTIONAL] = _parse_optional
_impl_functions[<int>_IMPL_NOT_ANY] = _parse_not_any
_impl_functions[<int>_IMPL_MATCH_FIRST] = _parse_match_first
_impl_functions[<int>_IMPL_ADAPTIVE_MATCH_FIRST] = _parse_adaptive_match_first

cdef inline object _parse_impl(_ParseState st, int impl, _ParserElementBase el, Py_ssize_t loc, bint do_actions):
    """Call the function for impl (see _impl_functions)."""
    if impl >= _IMPL_FIRST_TOKEN and not st.readable:
        impl = _IMPL_PYTHON
    return _impl_functions[impl](st, el, loc, do_actions)

# PARSE

cdef object _parse_no_cache_from_c(_ParseState st, _ParserElementBase el, Py_ssize_t loc, bint do_actions, bint call_pre_parse):
    """Do _parse_no_cache with _parse_no_cache_in_python."""
    _before_python(st)
    try:
        result = _parse_no_cache_in_python(el, st.instring, loc, True if do_actions else False, True if call_pre_parse else False)
    except (_ParseBaseException_cls, _IndexError_cls) as exc:
        return _fail_with(st, exc)
    return _unpack_python_result(st, result)

# the rest of what _parse_no_cache calls, called through these for the same reason as with _impl_functions
cdef Py_ssize_t (*_pre_parse_function)(_ParseState, _ParserElementBase, Py_ssize_t) except? -1
cdef object (*_make_results_function)(_ParseState, _ParserElementBase, object)
cdef object (*_run_actions_function)(_ParseState, _ParserElementBase, Py_ssize_t, object)
_pre_parse_function = _pre_parse_in_python
_make_results_function = _make_results
_run_actions_function = _run_actions

# the functions that parse an element in each _MODE, likewise
cdef object (*_mode_functions[_NUM_MODES])(_ParseState, _ParserElementBase, Py_ssize_t, bint, bint)

cdef object _parse_no_cache(_ParseState st, _ParserElementBase el, Py_ssize_t loc, bint do_actions, bint call_pre_parse):
    """Do what _parseNoCache does. Returns ParseResults, with where they ended in st.loc and who else might have them in
    st.toks_state, or None if it failed, with how in the rest of st."""
    cdef Py_ssize_t end_loc
    if el.impl == _IMPL_NO_CACHE_IN_PYTHON or el.c_debug is not False and el.c_debug or el.c_failAction is not None and el.c_failAction:
        return _mode_functions[<int>_MODE_PYTHON](st, el, loc, do_actions, call_pre_parse)

    if call_pre_parse and el.c_callPreparse:
        if el.pre_impl and st.readable and _is_empty(el.c_ignoreExprs):
            if el.c_skipWhitespace:
                loc = _skip_white_chars(st, el, loc)
        else:
            loc = _pre_parse_function(st, el, loc)
            if loc == _NO_LOC:
                return None
    toks = _parse_impl(st, el.impl, el, loc, do_actions)
    if toks is None:
        if st.fail_kind == _FAILED_INDEX_ERROR and (el.mayIndexError or loc >= st.length):
            _fail(st, st.length, el.c_errmsg, el)
        return None

    if toks is _none_tokens:
        toks = None
    if el.post_impl == _POST_SUPPRESS:
        toks = _no_tokens
    elif el.post_impl != _POST_NONE:
        if st.toks_state == _TOKS_CACHED and isinstance(toks, _ParseResultsBase):
            toks = _copy_ParseResults(toks)
            st.toks_state = _TOKS_OWNED
        if el.post_impl == _POST_GROUP:
            toks = [toks if toks is not _no_tokens else []]
        else:
            end_loc = st.loc
            _before_python(st)
            toks = _call_python(st, (<object>el).postParse, end_loc, toks if toks is not _no_tokens else [])
            if toks is _call_failed:
                return None
            st.loc = end_loc
            st.toks_state = _TOKS_FOREIGN

    toks = _make_results_function(st, el, toks)
    if not _is_empty(el.c_parseAction) and (do_actions or el.callDuringTry):
        return _run_actions_function(st, el, loc, toks)
    return toks

cdef object _make_lookup(_ParseState st, _ParserElementBase el, Py_ssize_t loc, bint do_actions, bint call_pre_parse):
    """Get the packrat cache key for a parse."""
    # [CPYPARSING] include packrat_context, merge callPreParse and doActions
    cdef int lookup_bools = (1 if call_pre_parse else 0) + (2 if do_actions else 0)
    return (el, st.instring, loc, lookup_bools, st.packrat_context)

cdef _cache_packrat_failure(_ParseState st, lookup, Py_ssize_t loc):
    """Cache how the latest parse, which was at loc, failed."""
    if st.fail_kind == _FAILED and type(st.fail_msg) is str:
        # (see _cache_parse_exception)
        if st.fail_loc == loc:
            _set_in_cache(st, lookup, st.fail_msg)
        else:
            _set_in_cache(st, lookup, (st.fail_loc, st.fail_msg))
    elif st.fail_kind != _FAILED_INDEX_ERROR:
        _cache_parse_exception(st.cache, lookup, _get_failure(st))

cdef inline _parsed_without_caching(_ParseState st, _ParserElementBase el, Py_ssize_t loc, bint failed):
    """Keep track of a parse of el at loc that wasn't worth caching."""
    global _incremental_highest_loc
    cdef Py_ssize_t furthest_loc
    if st.mode == _MODE_INCREMENTAL:
        if loc > _incremental_highest_loc:
            _incremental_highest_loc = loc
        # (see _parse_incremental)
        furthest_loc = max(loc, st.fail_loc if failed else st.loc)
        if furthest_loc > st.furthest_loc:
            st.furthest_loc = furthest_loc
    elif loc > st.highest_uncached_loc:
        st.highest_uncached_loc = loc
        st.highest_uncached_elem = el

cdef inline bint _is_empty(items):
    """Whether items (which is usually a list) is falsey."""
    if type(items) is _WatchedList or type(items) is list:
        return PyList_GET_SIZE(items) == 0
    return not items

cdef inline bint _is_simple(_ParserElementBase el):
    """Whether parsing el won't call anything from Python other than what parsing the elements in it calls."""
    return _is_empty(el.c_parseAction) and el.c_debug is False and el.c_failAction is None and el.pre_impl and _is_empty(el.c_ignoreExprs)

cdef bint _fails_quickly(_ParseState st, _ParserElementBase el, Py_ssize_t loc, bint call_pre_parse) except -1:
    """Whether parsing el at loc fails because the first token that it would try to match doesn't match, in which case
    this does everything that parsing it would do, other than caching the parses that failed. Checking that before
    looking up any of them in the cache is a lot faster, since most parses fail that way."""
    cdef Py_ssize_t start_loc
    cdef int depth = 0
    while depth < _MAX_QUICK_DEPTH:
        if not _is_ready(el):
            _get_ready_to_parse(el)
        # (parse actions only matter if parsing succeeds)
        if not el.parse_impl or el.c_debug is not False or el.c_failAction is not None or not el.pre_impl or not _is_empty(el.c_ignoreExprs):
            return False
        start_loc = loc
        if call_pre_parse and el.c_callPreparse and el.c_skipWhitespace:
            loc = _skip_white_chars(st, el, loc)
        if el.impl >= _IMPL_FIRST_TOKEN:
            if _match_token(st, el, loc) >= 0:
                return False
            _parsed_without_caching(st, el, start_loc, True)
            return True
        if el.impl == _IMPL_AND:
            exprs = _get_exprs(el)
            if not exprs:
                return False
            elem = exprs[0]
        elif el.impl == _IMPL_ENHANCE or el.impl == _IMPL_FOLLOWED_BY:
            elem = _get_expr(el)
        else:
            return False
        if not isinstance(elem, _ParserElementBase):
            return False
        call_pre_parse = el.impl == _IMPL_FOLLOWED_BY
        el = <_ParserElementBase>elem
        depth += 1
    return False

cdef bint _is_pure(_ParserElementBase el) except -1:
    """Whether succeeding at parsing el won't call anything from Python that could do anything."""
    if el.post_impl == _POST_PYTHON:
        return False
    if not _can_rely_on(el.c_parseAction):
        return False
    if _is_empty(el.c_parseAction):
        return True
    if not (<object>el).pureActions:
        return False
    # (the parse actions could have been changed since pureActions was set, without using addParseAction)
    pure_actions = (<object>el).__dict__.get("_pure_actions")
    if pure_actions is None:
        return True
    actions = tuple(el.c_parseAction)
    return len(actions) == len(pure_actions) and all(fn is pure_fn for fn, pure_fn in zip(actions, pure_actions))

cdef inline bint _is_pure_without_name(_ParserElementBase el) except -1:
    """Whether _is_pure(el) and what el matches can't be put in itself (see _make_results), since if it is, it makes a
    difference with packrat parsing whether el was parsed before."""
    return el.c_resultsName is None and _is_pure(el)

cdef struct _FirstChars:
    # what _load_first_chars has found so far for an element
    int state
    unsigned long long low_chars
    unsigned long long high_chars
    PyObject* elem  # (the element itself, for noticing that it contains itself)
    _FirstChars* outer  # the same for what _load_first_chars is being called for that contains it, or NULL

cdef int _load_first_chars(_ParserElementBase el, _FirstChars* outer) except -1:
    """Find out which ASCII characters parsing el has to be tried at. At any other ASCII character (that's where parsing
    el starts, after any whitespace that it skips), if first_state is _FIRST_FAILS, parsing el fails there, with the
    errmsg of first_elem (or of el, if that's None), or, if it's _FIRST_EMPTY, parsing el matches nothing, and in both
    cases, parsing el doesn't get any further or call anything from Python that could notice whether it did."""
    cdef Py_ssize_t epoch = _ready_epoch
    cdef _FirstChars first
    cdef void* stack_limit = _cPyparsing_get_stack_limit(False)
    if _cPyparsing_is_stack_used_up(&stack_limit):
        _raise_stack_used_up()
    if not _is_ready(el):
        _get_ready_to_parse(el)
    first.state = _FIRST_UNKNOWN
    first.low_chars = 0
    first.high_chars = 0
    first.elem = <PyObject*>el
    first.outer = outer
    first_elem = None
    # (starting over for every element each time that something changes would take longer than it saves if it kept changing)
    if not el.first_can_change:
        first_elem = _find_first_chars(el, &first)
    if first.state == _FIRST_UNKNOWN:
        # (so that nothing else that's looking at them while they're being set thinks that el can't start with something)
        first.low_chars = first.high_chars = ~<unsigned long long>0
    # set everything at once, since other threads could be parsing el too
    _lock()
    old_first_elem = el.first_elem
    el.first_elem = first_elem
    el.first_state = first.state
    el.low_first_chars = first.low_chars
    el.high_first_chars = first.high_chars
    _before_publishing()
    el.first_epoch = epoch
    _unlock()
    _keep_for_readers(old_first_elem)
    return 0

cdef int _add_first_chars(_FirstChars* first, _ParserElementBase sub) except -1:
    """Add the first chars of sub, which is in the element that first is for, to first, returning the first_state of sub."""
    cdef _FirstChars* outer = first
    while outer is not NULL:
        if outer.elem is <PyObject*>sub:
            return _FIRST_UNKNOWN
        outer = outer.outer
    if sub.first_epoch != _ready_epoch:
        _load_first_chars(sub, first)
    _after_check()
    first.low_chars |= sub.low_first_chars
    first.high_chars |= sub.high_first_chars
    return sub.first_state

cdef object _find_first_chars(_ParserElementBase el, _FirstChars* first):
    """Do what _load_first_chars does for el, setting first, and returning first_elem."""
    cdef _RegexScanner scan
    cdef Py_ssize_t min_width = 0
    cdef int impl = el.impl
    cdef int state
    cdef int c
    cdef bint matches_empty
    cdef list exprs
    if not el.parse_impl or el.c_debug or el.c_failAction or not el.pre_impl or not _is_empty(el.c_ignoreExprs) or not _can_rely_on(el.c_ignoreExprs):
        return None

    # whitespace could be skipped here even if it isn't by what el is in
    if el.c_skipWhitespace:
        if el.c_whiteChars is not el.white_chars and not _load_white_chars(el):
            return None
        first.low_chars = el.low_white_chars
        first.high_chars = el.high_white_chars

    if impl == _IMPL_SINGLE_CHAR or impl == _IMPL_LITERAL or impl == _IMPL_KEYWORD:
        if <long>el.first_char < 64:
            first.low_chars |= (<unsigned long long>1) << <long>el.first_char
        elif <long>el.first_char < 128:
            first.high_chars |= (<unsigned long long>1) << (<long>el.first_char - 64)
        first.state = _FIRST_FAILS
    elif impl == _IMPL_CASELESS_LITERAL:
        match = (<object>el).match
        for c in range(128):
            if match and chr(c).upper() == match[0]:
                if c < 64:
                    first.low_chars |= (<unsigned long long>1) << c
                else:
                    first.high_chars |= (<unsigned long long>1) << (c - 64)
        if match:
            first.state = _FIRST_FAILS
    elif impl == _IMPL_REGEX or impl == _IMPL_WORD_REGEX:
        elem = <object>el
        # (if it's already compiled, it could have been given flags of its own)
        flags = elem.__dict__["re"].flags if "re" in elem.__dict__ else elem.flags if impl == _IMPL_REGEX else 0
        scan = _scan_regex(elem.reString, flags, &min_width)
        if scan is not None and not flags & re.IGNORECASE:
            first.low_chars |= scan.low_first_chars
            first.high_chars |= scan.high_first_chars
            if min_width:
                first.state = _FIRST_FAILS
            elif not scan.opaque and _is_pure(el):
                first.state = _FIRST_EMPTY
    elif impl == _IMPL_EMPTY:
        if _is_pure(el):
            first.state = _FIRST_EMPTY
    elif impl == _IMPL_STRING_END:
        first.state = _FIRST_FAILS
    elif impl == _IMPL_AND or impl == _IMPL_MATCH_FIRST or impl == _IMPL_ADAPTIVE_MATCH_FIRST:
        # (_get_exprs always returns what it's given if that can be relied on)
        if not _can_rely_on(el.c_exprs):
            return None
        exprs = _get_exprs(el)
        matches_empty = False
        for elem in exprs:
            if not isinstance(elem, _ParserElementBase) or isinstance(elem, _ErrorStop_cls):
                return None
            state = _add_first_chars(first, <_ParserElementBase>elem)
            if impl == _IMPL_AND:
                if state != _FIRST_EMPTY:
                    first.state = state
                    return _get_first_elem(<_ParserElementBase>elem)
            elif state == _FIRST_UNKNOWN:
                return None
            elif state == _FIRST_EMPTY:
                matches_empty = True
        if impl != _IMPL_AND and not matches_empty:
            if exprs:
                first.state = _FIRST_FAILS
        elif exprs and impl != _IMPL_ADAPTIVE_MATCH_FIRST and _is_pure_without_name(el):
            first.state = _FIRST_EMPTY
    elif impl != _IMPL_NO_CACHE_IN_PYTHON and (
        impl != _IMPL_PYTHON or (<object>el).failsLikeExpr
    ):
        elem = _get_expr(el)
        if not isinstance(elem, _ParserElementBase):
            return None
        if (impl == _IMPL_MULTIPLE or impl == _IMPL_ZERO_OR_MORE) and (<object>el).not_ender is not None:
            return None
        state = _add_first_chars(first, <_ParserElementBase>elem)
        if impl == _IMPL_NOT_ANY:
            if not (<_ParserElementBase>elem).try_impl or state == _FIRST_UNKNOWN:
                pass
            elif state == _FIRST_EMPTY:
                first.state = _FIRST_FAILS
            elif _is_pure(el):
                first.state = _FIRST_EMPTY
        elif state == _FIRST_FAILS and (impl == _IMPL_ZERO_OR_MORE or impl == _IMPL_OPTIONAL):
            if _is_pure(el):
                first.state = _FIRST_EMPTY
        elif state == _FIRST_FAILS:
            first.state = _FIRST_FAILS
            return _get_first_elem(<_ParserElementBase>elem)
        elif state == _FIRST_EMPTY:
            if (impl == _IMPL_ENHANCE or impl == _IMPL_FOLLOWED_BY or impl == _IMPL_OPTIONAL) and _is_pure_without_name(el):
                first.state = _FIRST_EMPTY
    return None

cdef object _get_first_elem(_ParserElementBase sub):
    """Get what first_elem is for an element that fails when sub does."""
    first_elem = sub.first_elem
    return sub if first_elem is None else first_elem

def _get_first_chars(elem):
    """Python-level access to what _load_first_chars finds, for testing: a string of the ASCII characters that parsing elem
    has to be tried at, and whether it matches nothing at any other ASCII character (rather than failing there), or None if
    parsing it always has to be tried."""
    cdef _ParserElementBase el = elem
    _start_reading()
    try:
        if el.first_epoch != _ready_epoch:
            _load_first_chars(el, NULL)
        if el.first_state == _FIRST_UNKNOWN:
            return None
        return _get_chars(el.low_first_chars, el.high_first_chars), el.first_state == _FIRST_EMPTY
    finally:
        _stop_reading()

cdef inline bint _fails_at_first_char(_ParseState st, _ParserElementBase el, Py_ssize_t loc, bint call_pre_parse) except -1:
    """Whether parsing el at loc fails because it can't start with the character there, in which case this does everything
    that parsing it would do, other than caching what failed."""
    cdef Py_ssize_t start_loc = loc
    cdef long c
    if el.first_epoch != _ready_epoch:
        _load_first_chars(el, NULL)
    _after_check()
    if el.first_state != _FIRST_FAILS:
        return False
    if call_pre_parse and el.c_callPreparse and el.c_skipWhitespace:
        loc = _skip_white_chars(st, el, loc)
    if loc >= st.length:
        return False
    c = <long>_cPyparsing_str_char(st.instring, loc)
    if c >= 128 or ((el.low_first_chars >> c) if c < 64 else (el.high_first_chars >> (c - 64))) & 1:
        return False
    first_elem = el.first_elem
    if first_elem is None:
        first_elem = el
    _fail(st, loc, (<_ParserElementBase>first_elem).c_errmsg, first_elem)
    # (what's in el would have been parsed at loc)
    _parsed_without_caching(st, el, start_loc if el.impl >= _IMPL_FIRST_TOKEN or el.impl == _IMPL_CASELESS_LITERAL else loc, True)
    return True

cdef object _parse_elem(_ParseState st, elem, Py_ssize_t loc, bint do_actions, bint call_pre_parse):
    """Do what elem._parse(st.instring, loc, do_actions, call_pre_parse) would do (see _parse_no_cache)."""
    cdef _ParserElementBase el
    if not isinstance(elem, _ParserElementBase):
        return _parse_in_python(st, elem, loc, do_actions, call_pre_parse)
    # (everything that nests in the C-level parser goes through here)
    if _cPyparsing_is_stack_used_up(&st.stack_limit):
        _raise_stack_used_up()
    if loc < 0:
        st.readable = False
    el = <_ParserElementBase>elem
    if not _is_ready(el):
        _get_ready_to_parse(el)
    if not el.parse_impl or st.mode == _MODE_PYTHON:
        return _parse_in_python(st, elem, loc, do_actions, call_pre_parse)
    return _parse_in_mode(st, el, loc, do_actions, call_pre_parse, st.mode)

cdef object _parse_in_mode(_ParseState st, _ParserElementBase el, Py_ssize_t loc, bint do_actions, bint call_pre_parse, int mode):
    """Do what _parseNoCache, _parseCache, or _parseIncremental does, depending on mode (see _parse_no_cache)."""
    if mode == _MODE_NO_CACHE:
        return _parse_no_cache(st, el, loc, do_actions, call_pre_parse)
    if st.stale:
        _reload(st)
    if st.readable and (mode == _MODE_PACKRAT or _incremental_highest_instring is st.instring):
        if _fails_at_first_char(st, el, loc, call_pre_parse):
            return None
        if el.impl >= _IMPL_FIRST_TOKEN:
            if _is_simple(el):
                toks = _parse_no_cache(st, el, loc, do_actions, call_pre_parse)
                _parsed_without_caching(st, el, loc, toks is None)
                return toks
        elif el.impl >= _IMPL_ENHANCE:
            if el.impl <= _IMPL_AND and _fails_quickly(st, el, loc, call_pre_parse):
                return None
            # (what does little more than parse the one element in it, which gets cached itself, takes less time to do again
            #  than to cache, and is hardly ever done again; but see _is_pure_without_name)
            if mode == _MODE_PACKRAT and el.impl <= _IMPL_NOT_ANY and el.impl != _IMPL_AND and el.post_impl != _POST_PYTHON and el.c_resultsName is None and _is_simple(el):
                toks = _parse_no_cache(st, el, loc, do_actions, call_pre_parse)
                _parsed_without_caching(st, el, loc, toks is None)
                return toks
    return _mode_functions[mode](st, el, loc, do_actions, call_pre_parse)

cdef object _parse_packrat(_ParseState st, _ParserElementBase el, Py_ssize_t loc, bint do_actions, bint call_pre_parse):
    """Do what _parseCache does (see _parse_no_cache)."""
    lookup = _make_lookup(st, el, loc, do_actions, call_pre_parse)
    value = _get_from_cache(st, lookup)
    if value is not None:
        st.hits += 1
        # (see _cache_parse_exception for how failures are cached)
        if type(value) is str:
            return _fail(st, loc, value, None)
        if type(value) is tuple:
            toks = (<tuple>value)[1]
            if type(toks) is str:
                fail_loc = (<tuple>value)[0]
                if type(fail_loc) is int:
                    return _fail(st, fail_loc, toks, None)
                return _fail_with(st, _new_ParseException(st.instring, fail_loc, toks, None))
            st.loc = (<tuple>value)[0]
            st.toks_state = _TOKS_CACHED
            return toks
        # [CPYPARSING] fail with a copy, since raising the cached exception would give it a traceback,
        #  which would keep every frame it went through alive for as long as it's cached
        return _fail_with(st, _copy_parse_exception(value))

    st.misses += 1
    toks = _parse_no_cache(st, el, loc, do_actions, call_pre_parse)
    if st.stale:
        _reload(st)
    if toks is None:
        _cache_packrat_failure(st, lookup, loc)
        if st.fail_kind == _FAILED_INDEX_ERROR:
            return None
    elif st.toks_state == _TOKS_FOREIGN:
        _set_in_cache(st, lookup, (st.loc, toks.copy()))
    else:
        _set_in_cache(st, lookup, (st.loc, toks))
        st.toks_state = _TOKS_CACHED
    if loc > st.highest_cached_loc:
        st.highest_cached_loc = loc
    return toks

# INCREMENTAL MODE

# [CPYPARSING] the usefullness obj that the results of the parses done directly by the parse that's going on are cached
#  with (caches at start loc can't be reused, so start usefullness at False)
cdef list _incremental_parent_usefullness_obj = [False]

cdef _set_incremental_parent_usefullness_obj(list usefullness_obj):
    """Set _incremental_parent_usefullness_obj, which other threads could be using."""
    global _incremental_parent_usefullness_obj
    _lock()
    old_usefullness_obj = _incremental_parent_usefullness_obj
    _incremental_parent_usefullness_obj = usefullness_obj
    _unlock()
    _keep_for_readers(old_usefullness_obj)

cdef _reload_incremental(_ParseState st):
    """Do the part of _reload for incremental mode."""
    instring = st.instring
    # determine the prefixes and suffixes to check for caches
    all_prefixes_and_suffixes = _ParserElement_cls._instring_prefixes_and_suffixes
    prefixes_and_suffixes = all_prefixes_and_suffixes.get(instring)
    if prefixes_and_suffixes is None:  # this should only happen once per instring
        prefixes_and_suffixes = [
            # instring, common prefix len, common suffix len
            (instring, len(instring), len(instring)),
        ]
        for other_instring in list(all_prefixes_and_suffixes):  # (since another thread could be adding to it)
            # [CPYPARSING] compute common prefix/suffix lengths in C when possible
            common_prefix_len = _common_prefix_len(instring, other_instring)
            common_suffix_len = _common_suffix_len(instring, other_instring)
            if common_prefix_len or common_suffix_len:
                prefixes_and_suffixes.append((other_instring, common_prefix_len, common_suffix_len))
        # sort the strings with the largest common prefixes/suffixes to the front so we check them first
        prefixes_and_suffixes.sort(key=lambda s_pl_sl: sum(s_pl_sl[1:]), reverse=True)
        all_prefixes_and_suffixes[instring] = prefixes_and_suffixes
    st.prefixes_and_suffixes = prefixes_and_suffixes
    st.furthest_loc = _ParserElement_cls._furthest_locs[instring]
    st.cache_successes = bool(_ParserElement_cls._incremental_cache_successes)
    st.hybrid_mode = bool(_ParserElement_cls._incremental_hybrid_mode)

cdef _look_to_line_end(_ParseState st, _ParserElementBase el, Py_ssize_t loc):
    """Do what el._update_furthest_loc_for_regex(st.instring, loc, el.flags) would do (for a regex, which could look
    past where it matches)."""
    cdef Py_ssize_t line_end
    if el.is_multiline:
        if __diag__.warn_on_incremental_multiline_regex:
            warnings.warn("found multiline regex during incremental parsing; will hurt performance: " + repr(el), SyntaxWarning, stacklevel=1)
        st.furthest_loc = st.length - 1
    else:
        # (the previous search might have found the end of this line)
        if st.line_start <= loc <= st.line_end:
            line_end = st.line_end
        else:
            line_end = loc
            while line_end < st.length and _cPyparsing_str_char(st.instring, line_end) != u"\n":
                line_end += 1
            st.line_start = loc
            st.line_end = line_end
        if line_end >= st.length:
            line_end = st.length - 1
        if line_end > st.furthest_loc:
            st.furthest_loc = line_end

cdef object _parse_incremental(_ParseState st, _ParserElementBase el, Py_ssize_t loc, bint do_actions, bint call_pre_parse):
    """Do what _parseIncremental does (see _parse_no_cache)."""
    cdef Py_ssize_t prefix_len, suffix_len, hit_shift, hit_highest_loc_offset, loc_in_suffix, hit_furthest_loc, hit_loc
    cdef bint is_instring, hit_is_foreign, hit_is_fatal
    cdef int lookup_bools
    # [CPYPARSING] track the highest loc parsed at (see _incremental_highest_loc)
    global _incremental_highest_loc, _incremental_running_highest_loc
    cdef Py_ssize_t outer_highest_loc = _incremental_highest_loc
    outer_highest_instring = _read(_incremental_highest_instring)
    cdef Py_ssize_t outer_running_highest_loc = _incremental_running_highest_loc

    # update furthest_loc
    if loc > st.furthest_loc:
        st.furthest_loc = loc

    # try to find a hit
    hit = None
    hit_shift = 0  # [CPYPARSING] how far locations in the cache item we hit are from locations in instring
    hit_highest_loc_offset = 0
    hit_furthest_loc = 0
    hit_usefullness_obj = None
    # [CPYPARSING] whether the hit is a cache item for another string (see below)
    hit_is_foreign = False
    lookup_bools = (1 if call_pre_parse else 0) + (2 if do_actions else 0)
    cdef object loc_obj = loc
    lookup = (el, st.instring, loc_obj, lookup_bools, st.packrat_context)
    for other_instring, prefix_len, suffix_len in st.prefixes_and_suffixes:
        # [CPYPARSING] check the length too, since instring could just be a prefix of other_instring
        is_instring = prefix_len == st.length and len(other_instring) == st.length

        # look for prefix hit
        if (
            # always check instring itself here
            is_instring
            # or if we're in the common prefix (and not at the end of it)
            or loc < prefix_len - 1
        ):
            if other_instring is st.instring:
                other_lookup = lookup
            else:
                other_lookup = (el, other_instring, loc_obj, lookup_bools, st.packrat_context)
            cache_result = _get_from_cache(st, other_lookup)
            if cache_result is not None:
                cache_item, cache_furthest_loc, cache_highest_loc_offset, cache_usefullness_obj = cache_result
                if (
                    # if other_instring is instring
                    is_instring
                    # or we never looked past the end of the prefix
                    or cache_furthest_loc < prefix_len - 1
                    # then we can use this result
                ):
                    # we just used this cache item, so it's definitely useful
                    cache_usefullness_obj[0] = True
                    hit = cache_item
                    hit_highest_loc_offset = cache_highest_loc_offset
                    hit_furthest_loc = cache_furthest_loc
                    hit_usefullness_obj = cache_usefullness_obj
                    hit_is_foreign = not is_instring
                    break

        # otherwise look for suffix hit
        if (
            # don't recheck instring itself
            not is_instring
            # only check if we're in the common suffix (and not at the start of it)
            and loc > st.length - suffix_len
        ):
            loc_in_suffix = len(other_instring) - (st.length - loc)
            cache_result = _get_from_cache(st, (el, other_instring, loc_in_suffix, lookup_bools, st.packrat_context))
            if cache_result is not None:
                cache_item, cache_furthest_loc, cache_highest_loc_offset, cache_usefullness_obj = cache_result
                # we just used this cache item, so it's definitely useful
                cache_usefullness_obj[0] = True
                # the conditions above ensure that if we've gotten here,
                #  we can always use this result
                hit = cache_item
                hit_highest_loc_offset = cache_highest_loc_offset
                hit_furthest_loc = cache_furthest_loc
                hit_usefullness_obj = cache_usefullness_obj
                hit_is_foreign = True
                # [CPYPARSING] (but its locations are locations in other_instring)
                hit_shift = st.length - len(other_instring)
                break

    # [CPYPARSING] start tracking the highest loc parsed at in this parse
    if outer_highest_instring is not st.instring:
        _incremental_running_highest_loc = 0
    _set_incremental_highest_instring(st.instring)
    _incremental_highest_loc = loc

    # handle the hit if we got one
    if hit is not None:
        st.hits += 1
        # (if we found a successful parse, unlike _parse_packrat, we still
        #  need to actually run the parse actions since they might be greedy
        #  actions that need to actually be called in this parse, so that's handled below)
        if hit is not True:
            # [CPYPARSING] the parse whose result we're reusing got as high as its cache item says (relative to
            #  where it started, which is the same relative to loc in instring), and we're done parsing here
            _incremental_highest_loc = loc + hit_highest_loc_offset
            _end_incremental_highest_loc(st.instring, outer_highest_instring, outer_highest_loc, outer_running_highest_loc)
            if not st.hybrid_mode or isinstance(hit, int):   # failure; hit is exception loc
                # [CPYPARSING] the parse whose failure we're reusing looked as far as its cache item says, which
                #  the parses this is inside of depend on too
                hit_furthest_loc += hit_shift
                if hit_furthest_loc > st.furthest_loc:
                    st.furthest_loc = hit_furthest_loc
                # [CPYPARSING] (a fatal failure's exception loc is cached as ~loc; see _cache_incremental_failure)
                hit_loc = hit
                hit_is_fatal = hit_loc < 0
                hit_loc = (~hit_loc if hit_is_fatal else hit_loc) + hit_shift
                # [CPYPARSING] a cache item for another string is only found for this one while this one shares
                #  a prefix or suffix with it where the item is, so it's cached for this one too, for parsing a
                #  later string that shares a prefix or suffix with this one but not with the other one (such as
                #  after edits in two different places, each in its own parse)
                if hit_is_foreign:
                    _set_in_cache(st, lookup, (~hit_loc if hit_is_fatal else hit_loc, hit_furthest_loc, hit_highest_loc_offset, hit_usefullness_obj))
                # unlike _parse_packrat, we don't cache the full exception,
                #  so we need to rebuild it here, which can make exceptions a bit wonky
                #  [CPYPARSING] (a fatal failure is raised again as a ParseSyntaxException, whatever kind of
                #  ParseFatalException it was)
                if hit_is_fatal:
                    return _fail_with(st, _ParseSyntaxException_cls(st.instring, hit_loc, el.c_errmsg, el))
                return _fail(st, hit_loc, el.c_errmsg, el)
            else:  # hybrid success; hit is (new_loc, ret_toks)
                new_loc, toks = hit
                st.loc = new_loc + hit_shift
                st.toks_state = _TOKS_CACHED
                return toks
    else:
        # otherwise do miss behavior
        st.misses += 1

    outer_parent_usefullness_obj = _read(_incremental_parent_usefullness_obj)
    # by default, assume inner caches are useful, so they don't get cleared inside this parse
    _set_incremental_parent_usefullness_obj([True])
    try:
        toks = _parse_no_cache(st, el, loc, do_actions, call_pre_parse)
        if st.stale:
            _reload(st)

        # _parse_incremental only caches the minimum necessary information to limit
        #  the memory footprint of very large caches
        if toks is None:
            if st.fail_kind != _FAILED_INDEX_ERROR:
                _cache_incremental_failure(st, lookup if hit is None else None, outer_parent_usefullness_obj, _incremental_highest_loc - loc)
        else:
            # but if we're caching a success for the outer parse, then we will need inner cache items to reparse
            # _incremental_parent_usefullness_obj[0] = True  # not necessary because it's our default assumption
            if hit is None:
                # update furthest_loc
                if st.loc > st.furthest_loc:
                    st.furthest_loc = st.loc
                # when not in hybrid mode, we don't have to cache toks,
                #  since we just recompute the parse action anyway on a success
                if st.hybrid_mode:
                    # on hybrid success, cache ((new_loc, toks), furthest loc, highest loc offset, usefullness_obj)
                    _set_in_cache(st, lookup, ((st.loc, toks.copy()), st.furthest_loc, _incremental_highest_loc - loc, outer_parent_usefullness_obj))
                elif st.cache_successes:
                    # on non-hybrid success, cache (True, furthest loc, highest loc offset, usefullness_obj)
                    _set_in_cache(st, lookup, (True, st.furthest_loc, _incremental_highest_loc - loc, outer_parent_usefullness_obj))
        return toks
    finally:
        _set_incremental_parent_usefullness_obj(outer_parent_usefullness_obj)
        _end_incremental_highest_loc(st.instring, outer_highest_instring, outer_highest_loc, outer_running_highest_loc)

cdef _cache_incremental_failure(_ParseState st, lookup, outer_parent_usefullness_obj, Py_ssize_t highest_loc_offset):
    """Cache how the latest parse failed in incremental mode (if lookup isn't None)."""
    cdef Py_ssize_t fail_loc
    # if we're caching a failure for the outer parse, then any inner cache items probably won't be needed
    _incremental_parent_usefullness_obj[0] = False
    if lookup is not None:
        fail_loc = _get_fail_loc(st) if st.fail_kind <= _FAILED_PARSE_EXCEPTION else st.fail_exc.loc
        # update furthest_loc
        if fail_loc > st.furthest_loc:
            st.furthest_loc = fail_loc
        # on failure, cache (exception loc, furthest loc, highest loc offset, usefullness_obj)
        #  [CPYPARSING] where the exception loc of a fatal failure (a ParseFatalException, such as the
        #  ParseSyntaxException after an ErrorStop) is cached as ~loc (which is negative), so that reusing it raises
        #  an exception that stops parsing too, rather than one that lets parsing go on to try something else
        _set_in_cache(st, lookup, (~fail_loc if st.fail_kind == _FAILED_FATAL else fail_loc, st.furthest_loc, highest_loc_offset, outer_parent_usefullness_obj))

# CALLS FROM PYTHON

cdef object _return_to_python(_ParseState st, toks):
    """Get what a call from Python should return (or raise) for the latest parse, given the tokens that it got."""
    _finish(st)
    if toks is None:
        raise _get_failure(st)
    if toks is _no_tokens:
        toks = []
    elif toks is _none_tokens:
        toks = None
    elif st.toks_state == _TOKS_CACHED and isinstance(toks, _ParseResultsBase):
        toks = _copy_ParseResults(toks)
    return st.loc, toks

_mode_functions[<int>_MODE_PYTHON] = _parse_no_cache_from_c
_mode_functions[<int>_MODE_NO_CACHE] = _parse_no_cache
_mode_functions[<int>_MODE_PACKRAT] = _parse_packrat
_mode_functions[<int>_MODE_INCREMENTAL] = _parse_incremental

cdef object _parse_from_python(elem, instring, Py_ssize_t loc, doActions, callPreParse, int mode):
    """Implement _parseNoCache, _parseCache, or _parseIncremental, depending on mode."""
    cdef _ParserElementBase el = elem
    cdef _ParseState st = _new_state(instring, loc)
    if not _is_ready(el):
        _get_ready_to_parse(el)
    return _return_to_python(st, _parse_in_mode(st, el, loc, bool(doActions), bool(callPreParse), mode))

cdef object _parseImpl_from_python(elem, instring, Py_ssize_t loc, doActions, int impl):
    """Implement the parseImpl method that impl is for."""
    cdef _ParserElementBase el = elem
    cdef _ParseState st = _new_state(instring, loc)
    if not _is_ready(el):
        _get_ready_to_parse(el)
    return _return_to_python(st, _parse_impl(st, impl, el, loc, bool(doActions)))


class OnlyOnce(object):
    """Wrapper for parse actions, to ensure they are only called once.
    """
    def __init__(self, methodCall):
        self.callable = _trim_arity(methodCall)
        self.called = False
    def __call__(self, s, l, t):
        if not self.called:
            results = self.callable(s, l, t)
            self.called = True
            return results
        raise ParseException(s, l, "")
    def reset(self):
        self.called = False

def traceParseAction(f):
    """Decorator for debugging parse actions.

    When the parse action is called, this decorator will print
    ``">> entering method-name(line:<current_source_line>, <parse_location>, <matched_tokens>)"``.
    When the parse action completes, the decorator will print
    ``"<<"`` followed by the returned value, or any exception that the parse action raised.

    Example::

        wd = Word(alphas)

        @traceParseAction
        def remove_duplicate_chars(tokens):
            return ''.join(sorted(set(''.join(tokens))))

        wds = OneOrMore(wd).setParseAction(remove_duplicate_chars)
        print(wds.parseString("slkdjs sld sldd sdlf sdljf"))

    prints::

        >>entering remove_duplicate_chars(line: 'slkdjs sld sldd sdlf sdljf', 0, (['slkdjs', 'sld', 'sldd', 'sdlf', 'sdljf'], {}))
        <<leaving remove_duplicate_chars (ret: 'dfjkls')
        ['dfjkls']
    """
    f = _trim_arity(f)
    def z(*paArgs):
        thisFunc = f.__name__
        s, l, t = paArgs[-3:]
        if len(paArgs) > 3:
            thisFunc = paArgs[0].__class__.__name__ + '.' + thisFunc
        sys.stderr.write(">>entering %s(line: '%s', %d, %r)\n" % (thisFunc, line(l, s), l, t))
        try:
            ret = f(*paArgs)
        except Exception as exc:
            sys.stderr.write("<<leaving %s (exception: %s)\n" % (thisFunc, exc))
            raise
        sys.stderr.write("<<leaving %s (ret: %r)\n" % (thisFunc, ret))
        return ret
    try:
        z.__name__ = f.__name__
    except AttributeError:
        pass
    return z

#
# global helpers
#
def delimitedList(expr, delim=",", combine=False):
    """Helper to define a delimited list of expressions - the delimiter
    defaults to ','. By default, the list elements and delimiters can
    have intervening whitespace, and comments, but this can be
    overridden by passing ``combine=True`` in the constructor. If
    ``combine`` is set to ``True``, the matching tokens are
    returned as a single token string, with the delimiters included;
    otherwise, the matching tokens are returned as a list of tokens,
    with the delimiters suppressed.

    Example::

        delimitedList(Word(alphas)).parseString("aa,bb,cc") # -> ['aa', 'bb', 'cc']
        delimitedList(Word(hexnums), delim=':', combine=True).parseString("AA:BB:CC:DD:EE") # -> ['AA:BB:CC:DD:EE']
    """
    dlName = _ustr(expr) + " [" + _ustr(delim) + " " + _ustr(expr) + "]..."
    if combine:
        return Combine(expr + ZeroOrMore(delim + expr)).setName(dlName)
    else:
        return (expr + ZeroOrMore(Suppress(delim) + expr)).setName(dlName)

def countedArray(expr, intExpr=None):
    """Helper to define a counted list of expressions.

    This helper defines a pattern of the form::

        integer expr expr expr...

    where the leading integer tells how many expr expressions follow.
    The matched tokens returns the array of expr tokens as a list - the
    leading count token is suppressed.

    If ``intExpr`` is specified, it should be a pyparsing expression
    that produces an integer value.

    Example::

        countedArray(Word(alphas)).parseString('2 ab cd ef')  # -> ['ab', 'cd']

        # in this parser, the leading integer value is given in binary,
        # '10' indicating that 2 values are in the array
        binaryConstant = Word('01').setParseAction(lambda t: int(t[0], 2))
        countedArray(Word(alphas), intExpr=binaryConstant).parseString('10 ab cd ef')  # -> ['ab', 'cd']
    """
    arrayExpr = Forward()
    def countFieldParseAction(s, l, t):
        n = t[0]
        arrayExpr << (n and Group(And([expr] * n)) or Group(empty))
        return []
    if intExpr is None:
        intExpr = Word(nums).setParseAction(lambda t: int(t[0]))
    else:
        intExpr = intExpr.copy()
    intExpr.setName("arrayLen")
    intExpr.addParseAction(countFieldParseAction, callDuringTry=True)
    return (intExpr + arrayExpr).setName('(len) ' + _ustr(expr) + '...')

def _flatten(L):
    ret = []
    for i in L:
        if isinstance(i, list):
            ret.extend(_flatten(i))
        else:
            ret.append(i)
    return ret

def matchPreviousLiteral(expr):
    """Helper to define an expression that is indirectly defined from
    the tokens matched in a previous expression, that is, it looks for
    a 'repeat' of a previous expression.  For example::

        first = Word(nums)
        second = matchPreviousLiteral(first)
        matchExpr = first + ":" + second

    will match ``"1:1"``, but not ``"1:2"``.  Because this
    matches a previous literal, will also match the leading
    ``"1:1"`` in ``"1:10"``. If this is not desired, use
    :class:`matchPreviousExpr`. Do *not* use with packrat parsing
    enabled.
    """
    rep = Forward()
    def copyTokenToRepeater(s, l, t):
        if t:
            if len(t) == 1:
                rep << t[0]
            else:
                # flatten t tokens
                tflat = _flatten(t.asList())
                rep << And(Literal(tt) for tt in tflat)
        else:
            rep << Empty()
    expr.addParseAction(copyTokenToRepeater, callDuringTry=True)
    rep.setName('(prev) ' + _ustr(expr))
    return rep

def matchPreviousExpr(expr):
    """Helper to define an expression that is indirectly defined from
    the tokens matched in a previous expression, that is, it looks for
    a 'repeat' of a previous expression.  For example::

        first = Word(nums)
        second = matchPreviousExpr(first)
        matchExpr = first + ":" + second

    will match ``"1:1"``, but not ``"1:2"``.  Because this
    matches by expressions, will *not* match the leading ``"1:1"``
    in ``"1:10"``; the expressions are evaluated first, and then
    compared, so ``"1"`` is compared with ``"10"``. Do *not* use
    with packrat parsing enabled.
    """
    rep = Forward()
    e2 = expr.copy()
    rep <<= e2
    def copyTokenToRepeater(s, l, t):
        matchTokens = _flatten(t.asList())
        def mustMatchTheseTokens(s, l, t):
            theseTokens = _flatten(t.asList())
            if theseTokens != matchTokens:
                raise ParseException('', 0, '')
        rep.setParseAction(mustMatchTheseTokens, callDuringTry=True)
    expr.addParseAction(copyTokenToRepeater, callDuringTry=True)
    rep.setName('(prev) ' + _ustr(expr))
    return rep

def _escapeRegexRangeChars(s):
    # ~  escape these chars: ^-[]
    for c in r"\^-[]":
        s = s.replace(c, _bslash + c)
    s = s.replace("\n", r"\n")
    s = s.replace("\t", r"\t")
    return _ustr(s)

def oneOf(strs, caseless=False, useRegex=True, asKeyword=False):
    """Helper to quickly define a set of alternative Literals, and makes
    sure to do longest-first testing when there is a conflict,
    regardless of the input order, but returns
    a :class:`MatchFirst` for best performance.

    Parameters:

     - strs - a string of space-delimited literals, or a collection of
       string literals
     - caseless - (default= ``False``) - treat all literals as
       caseless
     - useRegex - (default= ``True``) - as an optimization, will
       generate a Regex object; otherwise, will generate
       a :class:`MatchFirst` object (if ``caseless=True`` or ``asKeyword=True``, or if
       creating a :class:`Regex` raises an exception)
     - asKeyword - (default=``False``) - enforce Keyword-style matching on the
       generated expressions

    Example::

        comp_oper = oneOf("< = > <= >= !=")
        var = Word(alphas)
        number = Word(nums)
        term = var | number
        comparison_expr = term + comp_oper + term
        print(comparison_expr.searchString("B = 12  AA=23 B<=AA AA>12"))

    prints::

        [['B', '=', '12'], ['AA', '=', '23'], ['B', '<=', 'AA'], ['AA', '>', '12']]
    """
    if isinstance(caseless, basestring):
        warnings.warn("More than one string argument passed to oneOf, pass "
                      "choices as a list or space-delimited string", stacklevel=2)

    if caseless:
        isequal = (lambda a, b: a.upper() == b.upper())
        masks = (lambda a, b: b.upper().startswith(a.upper()))
        parseElementClass = CaselessKeyword if asKeyword else CaselessLiteral
    else:
        isequal = (lambda a, b: a == b)
        masks = (lambda a, b: b.startswith(a))
        parseElementClass = Keyword if asKeyword else Literal

    symbols = []
    if isinstance(strs, basestring):
        symbols = strs.split()
    elif isinstance(strs, Iterable):
        symbols = list(strs)
    else:
        warnings.warn("Invalid argument to oneOf, expected string or iterable",
                      SyntaxWarning, stacklevel=2)
    if not symbols:
        return NoMatch()

    if not asKeyword:
        # if not producing keywords, need to reorder to take care to avoid masking
        # longer choices with shorter ones
        i = 0
        while i < len(symbols) - 1:
            cur = symbols[i]
            for j, other in enumerate(symbols[i + 1:]):
                if isequal(other, cur):
                    del symbols[i + j + 1]
                    break
                elif masks(cur, other):
                    del symbols[i + j + 1]
                    symbols.insert(i, other)
                    break
            else:
                i += 1

    if not (caseless or asKeyword) and useRegex:
        # ~ print (strs, "->", "|".join([_escapeRegexChars(sym) for sym in symbols]))
        try:
            if len(symbols) == len("".join(symbols)):
                return Regex("[%s]" % "".join(_escapeRegexRangeChars(sym) for sym in symbols)).setName(' | '.join(symbols))
            else:
                return Regex("|".join(re.escape(sym) for sym in symbols)).setName(' | '.join(symbols))
        except Exception:
            warnings.warn("Exception creating Regex for oneOf, building MatchFirst",
                    SyntaxWarning, stacklevel=2)

    # last resort, just use MatchFirst
    return MatchFirst(parseElementClass(sym) for sym in symbols).setName(' | '.join(symbols))

def dictOf(key, value):
    """Helper to easily and clearly define a dictionary by specifying
    the respective patterns for the key and value.  Takes care of
    defining the :class:`Dict`, :class:`ZeroOrMore`, and
    :class:`Group` tokens in the proper order.  The key pattern
    can include delimiting markers or punctuation, as long as they are
    suppressed, thereby leaving the significant key text.  The value
    pattern can include named results, so that the :class:`Dict` results
    can include named token fields.

    Example::

        text = "shape: SQUARE posn: upper left color: light blue texture: burlap"
        attr_expr = (label + Suppress(':') + OneOrMore(data_word, stopOn=label).setParseAction(' '.join))
        print(OneOrMore(attr_expr).parseString(text).dump())

        attr_label = label
        attr_value = Suppress(':') + OneOrMore(data_word, stopOn=label).setParseAction(' '.join)

        # similar to Dict, but simpler call format
        result = dictOf(attr_label, attr_value).parseString(text)
        print(result.dump())
        print(result['shape'])
        print(result.shape)  # object attribute access works too
        print(result.asDict())

    prints::

        [['shape', 'SQUARE'], ['posn', 'upper left'], ['color', 'light blue'], ['texture', 'burlap']]
        - color: light blue
        - posn: upper left
        - shape: SQUARE
        - texture: burlap
        SQUARE
        SQUARE
        {'color': 'light blue', 'shape': 'SQUARE', 'posn': 'upper left', 'texture': 'burlap'}
    """
    return Dict(OneOrMore(Group(key + value)))

def originalTextFor(expr, asString=True):
    """Helper to return the original, untokenized text for a given
    expression.  Useful to restore the parsed fields of an HTML start
    tag into the raw tag text itself, or to revert separate tokens with
    intervening whitespace back to the original matching input text. By
    default, returns astring containing the original parsed text.

    If the optional ``asString`` argument is passed as
    ``False``, then the return value is
    a :class:`ParseResults` containing any results names that
    were originally matched, and a single token containing the original
    matched text from the input string.  So if the expression passed to
    :class:`originalTextFor` contains expressions with defined
    results names, you must set ``asString`` to ``False`` if you
    want to preserve those results name values.

    Example::

        src = "this is test <b> bold <i>text</i> </b> normal text "
        for tag in ("b", "i"):
            opener, closer = makeHTMLTags(tag)
            patt = originalTextFor(opener + SkipTo(closer) + closer)
            print(patt.searchString(src)[0])

    prints::

        ['<b> bold <i>text</i> </b>']
        ['<i>text</i>']
    """
    locMarker = Empty().setParseAction(lambda s, loc, t: loc)
    locMarker.pureActions = True  # [CPYPARSING]
    endlocMarker = locMarker.copy()
    endlocMarker.callPreparse = False
    matchExpr = locMarker("_original_start") + expr + endlocMarker("_original_end")
    if asString:
        extractText = lambda s, l, t: s[t._original_start: t._original_end]
    else:
        def extractText(s, l, t):
            t[:] = [s[t.pop('_original_start'):t.pop('_original_end')]]
    matchExpr.setParseAction(extractText)
    matchExpr.ignoreExprs = expr.ignoreExprs
    return matchExpr

def ungroup(expr):
    """Helper to undo pyparsing's default grouping of And expressions,
    even if all but one are non-empty.
    """
    return TokenConverter(expr).addParseAction(lambda t: t[0])

def locatedExpr(expr):
    """Helper to decorate a returned token with its starting and ending
    locations in the input string.

    This helper adds the following results names:

     - locn_start = location where matched expression begins
     - locn_end = location where matched expression ends
     - value = the actual parsed results

    Be careful if the input text contains ``<TAB>`` characters, you
    may want to call :class:`ParserElement.parseWithTabs`

    Example::

        wd = Word(alphas)
        for match in locatedExpr(wd).searchString("ljsdf123lksdjjf123lkkjj1222"):
            print(match)

    prints::

        [[0, 'ljsdf', 5]]
        [[8, 'lksdjjf', 15]]
        [[18, 'lkkjj', 23]]
    """
    locator = Empty().setParseAction(lambda s, l, t: l)
    locator.pureActions = True  # [CPYPARSING]
    return Group(locator("locn_start") + expr("value") + locator.copy().leaveWhitespace()("locn_end"))


# convenience constants for positional expressions
empty       = Empty().setName("empty")
lineStart   = LineStart().setName("lineStart")
lineEnd     = LineEnd().setName("lineEnd")
stringStart = StringStart().setName("stringStart")
stringEnd   = StringEnd().setName("stringEnd")

_escapedPunc = Word(_bslash, r"\[]-*.$+^?()~ ", exact=2).setParseAction(lambda s, l, t: t[0][1])
_escapedHexChar = Regex(r"\\0?[xX][0-9a-fA-F]+").setParseAction(lambda s, l, t: unichr(int(t[0].lstrip(r'\0x'), 16)))
_escapedOctChar = Regex(r"\\0[0-7]+").setParseAction(lambda s, l, t: unichr(int(t[0][1:], 8)))
_singleChar = _escapedPunc | _escapedHexChar | _escapedOctChar | CharsNotIn(r'\]', exact=1)
_charRange = Group(_singleChar + Suppress("-") + _singleChar)
_reBracketExpr = Literal("[") + Optional("^").setResultsName("negate") + Group(OneOrMore(_charRange | _singleChar)).setResultsName("body") + "]"

def srange(s):
    r"""Helper to easily define string ranges for use in Word
    construction. Borrows syntax from regexp '[]' string range
    definitions::

        srange("[0-9]")   -> "0123456789"
        srange("[a-z]")   -> "abcdefghijklmnopqrstuvwxyz"
        srange("[a-z$_]") -> "abcdefghijklmnopqrstuvwxyz$_"

    The input string must be enclosed in []'s, and the returned string
    is the expanded character set joined into a single string. The
    values enclosed in the []'s may be:

     - a single character
     - an escaped character with a leading backslash (such as ``\-``
       or ``\]``)
     - an escaped hex character with a leading ``'\x'``
       (``\x21``, which is a ``'!'`` character) (``\0x##``
       is also supported for backwards compatibility)
     - an escaped octal character with a leading ``'\0'``
       (``\041``, which is a ``'!'`` character)
     - a range of any of the above, separated by a dash (``'a-z'``,
       etc.)
     - any combination of the above (``'aeiouy'``,
       ``'a-zA-Z0-9_$'``, etc.)
    """
    _expanded = lambda p: p if not isinstance(p, ParseResults) else ''.join(unichr(c) for c in range(ord(p[0]), ord(p[1]) + 1))
    try:
        return "".join(_expanded(part) for part in _reBracketExpr.parseString(s).body)
    except Exception:
        return ""

def matchOnlyAtCol(n):
    """Helper method for defining parse actions that require matching at
    a specific column in the input text.
    """
    def verifyCol(strg, locn, toks):
        if col(locn, strg) != n:
            raise ParseException(strg, locn, "matched token not at column %d" % n)
    return verifyCol

def replaceWith(replStr):
    """Helper method for common parse actions that simply return
    a literal value.  Especially useful when used with
    :class:`transformString<ParserElement.transformString>` ().

    Example::

        num = Word(nums).setParseAction(lambda toks: int(toks[0]))
        na = oneOf("N/A NA").setParseAction(replaceWith(math.nan))
        term = na | num

        OneOrMore(term).parseString("324 234 N/A 234") # -> [324, 234, nan, 234]
    """
    return lambda s, l, t: [replStr]

def removeQuotes(s, l, t):
    """Helper parse action for removing quotation marks from parsed
    quoted strings.

    Example::

        # by default, quotation marks are included in parsed results
        quotedString.parseString("'Now is the Winter of our Discontent'") # -> ["'Now is the Winter of our Discontent'"]

        # use removeQuotes to strip quotation marks from parsed results
        quotedString.setParseAction(removeQuotes)
        quotedString.parseString("'Now is the Winter of our Discontent'") # -> ["Now is the Winter of our Discontent"]
    """
    return t[0][1:-1]

def tokenMap(func, *args):
    """Helper to define a parse action by mapping a function to all
    elements of a ParseResults list. If any additional args are passed,
    they are forwarded to the given function as additional arguments
    after the token, as in
    ``hex_integer = Word(hexnums).setParseAction(tokenMap(int, 16))``,
    which will convert the parsed data to an integer using base 16.

    Example (compare the last to example in :class:`ParserElement.transformString`::

        hex_ints = OneOrMore(Word(hexnums)).setParseAction(tokenMap(int, 16))
        hex_ints.runTests('''
            00 11 22 aa FF 0a 0d 1a
            ''')

        upperword = Word(alphas).setParseAction(tokenMap(str.upper))
        OneOrMore(upperword).runTests('''
            my kingdom for a horse
            ''')

        wd = Word(alphas).setParseAction(tokenMap(str.title))
        OneOrMore(wd).setParseAction(' '.join).runTests('''
            now is the winter of our discontent made glorious summer by this sun of york
            ''')

    prints::

        00 11 22 aa FF 0a 0d 1a
        [0, 17, 34, 170, 255, 10, 13, 26]

        my kingdom for a horse
        ['MY', 'KINGDOM', 'FOR', 'A', 'HORSE']

        now is the winter of our discontent made glorious summer by this sun of york
        ['Now Is The Winter Of Our Discontent Made Glorious Summer By This Sun Of York']
    """
    def pa(s, l, t):
        return [func(tokn, *args) for tokn in t]

    try:
        func_name = getattr(func, '__name__',
                            getattr(func, '__class__').__name__)
    except Exception:
        func_name = str(func)
    pa.__name__ = func_name

    return pa

upcaseTokens = tokenMap(lambda t: _ustr(t).upper())
"""(Deprecated) Helper parse action to convert tokens to upper case.
Deprecated in favor of :class:`pyparsing_common.upcaseTokens`"""

downcaseTokens = tokenMap(lambda t: _ustr(t).lower())
"""(Deprecated) Helper parse action to convert tokens to lower case.
Deprecated in favor of :class:`pyparsing_common.downcaseTokens`"""

def _makeTags(tagStr, xml,
              suppress_LT=Suppress("<"),
              suppress_GT=Suppress(">")):
    """Internal helper to construct opening and closing tag expressions, given a tag name"""
    if isinstance(tagStr, basestring):
        resname = tagStr
        tagStr = Keyword(tagStr, caseless=not xml)
    else:
        resname = tagStr.name

    tagAttrName = Word(alphas, alphanums + "_-:")
    if xml:
        tagAttrValue = dblQuotedString.copy().setParseAction(removeQuotes)
        openTag = (suppress_LT
                   + tagStr("tag")
                   + Dict(ZeroOrMore(Group(tagAttrName + Suppress("=") + tagAttrValue)))
                   + Optional("/", default=[False])("empty").setParseAction(lambda s, l, t: t[0] == '/')
                   + suppress_GT)
    else:
        tagAttrValue = quotedString.copy().setParseAction(removeQuotes) | Word(printables, excludeChars=">")
        openTag = (suppress_LT
                   + tagStr("tag")
                   + Dict(ZeroOrMore(Group(tagAttrName.setParseAction(downcaseTokens)
                                           + Optional(Suppress("=") + tagAttrValue))))
                   + Optional("/", default=[False])("empty").setParseAction(lambda s, l, t: t[0] == '/')
                   + suppress_GT)
    closeTag = Combine(_L("</") + tagStr + ">", adjacent=False)

    openTag.setName("<%s>" % resname)
    # add start<tagname> results name in parse action now that ungrouped names are not reported at two levels
    openTag.addParseAction(lambda t: t.__setitem__("start" + "".join(resname.replace(":", " ").title().split()), t.copy()))
    closeTag = closeTag("end" + "".join(resname.replace(":", " ").title().split())).setName("</%s>" % resname)
    openTag.tag = resname
    closeTag.tag = resname
    openTag.tag_body = SkipTo(closeTag())
    return openTag, closeTag

def makeHTMLTags(tagStr):
    """Helper to construct opening and closing tag expressions for HTML,
    given a tag name. Matches tags in either upper or lower case,
    attributes with namespaces and with quoted or unquoted values.

    Example::

        text = '<td>More info at the <a href="https://github.com/pyparsing/pyparsing/wiki">pyparsing</a> wiki page</td>'
        # makeHTMLTags returns pyparsing expressions for the opening and
        # closing tags as a 2-tuple
        a, a_end = makeHTMLTags("A")
        link_expr = a + SkipTo(a_end)("link_text") + a_end

        for link in link_expr.searchString(text):
            # attributes in the <A> tag (like "href" shown here) are
            # also accessible as named results
            print(link.link_text, '->', link.href)

    prints::

        pyparsing -> https://github.com/pyparsing/pyparsing/wiki
    """
    return _makeTags(tagStr, False)

def makeXMLTags(tagStr):
    """Helper to construct opening and closing tag expressions for XML,
    given a tag name. Matches tags only in the given upper/lower case.

    Example: similar to :class:`makeHTMLTags`
    """
    return _makeTags(tagStr, True)

# [CPYPARSING] withAttribute must be a class
class BaseWithAttribute(object):
    ANY_VALUE = object()

    def __call__(self, *args, **attrDict):
        """Helper to create a validating parse action to be used with start
        tags created with :class:`makeXMLTags` or
        :class:`makeHTMLTags`. Use ``withAttribute`` to qualify
        a starting tag with a required attribute value, to avoid false
        matches on common tags such as ``<TD>`` or ``<DIV>``.

        Call ``withAttribute`` with a series of attribute names and
        values. Specify the list of filter attributes names and values as:

         - keyword arguments, as in ``(align="right")``, or
         - as an explicit dict with ``**`` operator, when an attribute
           name is also a Python reserved word, as in ``**{"class":"Customer", "align":"right"}``
         - a list of name-value tuples, as in ``(("ns1:class", "Customer"), ("ns2:align", "right"))``

        For attribute names with a namespace prefix, you must use the second
        form.  Attribute names are matched insensitive to upper/lower case.

        If just testing for ``class`` (with or without a namespace), use
        :class:`withClass`.

        To verify that the attribute exists, but without specifying a value,
        pass ``withAttribute.ANY_VALUE`` as the value.

        Example::

            html = '''
                <div>
                Some text
                <div type="grid">1 4 0 1 0</div>
                <div type="graph">1,3 2,3 1,1</div>
                <div>this has no type</div>
                </div>

            '''
            div,div_end = makeHTMLTags("div")

            # only match div tag having a type attribute with value "grid"
            div_grid = div().setParseAction(withAttribute(type="grid"))
            grid_expr = div_grid + SkipTo(div | div_end)("body")
            for grid_header in grid_expr.searchString(html):
                print(grid_header.body)

            # construct a match with any div tag having a type attribute, regardless of the value
            div_any_type = div().setParseAction(withAttribute(type=withAttribute.ANY_VALUE))
            div_expr = div_any_type + SkipTo(div | div_end)("body")
            for div_header in div_expr.searchString(html):
                print(div_header.body)

        prints::

            1 4 0 1 0

            1 4 0 1 0
            1,3 2,3 1,1
        """
        if args:
            attrs = args[:]
        else:
            attrs = attrDict.items()
        attrs = [(k, v) for k, v in attrs]
        def pa(s, l, tokens):
            for attrName, attrValue in attrs:
                if attrName not in tokens:
                    raise ParseException(s, l, "no matching attribute " + attrName)
                if attrValue != withAttribute.ANY_VALUE and tokens[attrName] != attrValue:
                    raise ParseException(s, l, "attribute '%s' has value '%s', must be '%s'" %
                                                (attrName, tokens[attrName], attrValue))
        return pa

# [CPYPARSING] set withAttribute
withAttribute = BaseWithAttribute()

def withClass(classname, namespace=''):
    """Simplified version of :class:`withAttribute` when
    matching on a div class - made difficult because ``class`` is
    a reserved word in Python.

    Example::

        html = '''
            <div>
            Some text
            <div class="grid">1 4 0 1 0</div>
            <div class="graph">1,3 2,3 1,1</div>
            <div>this &lt;div&gt; has no class</div>
            </div>

        '''
        div,div_end = makeHTMLTags("div")
        div_grid = div().setParseAction(withClass("grid"))

        grid_expr = div_grid + SkipTo(div | div_end)("body")
        for grid_header in grid_expr.searchString(html):
            print(grid_header.body)

        div_any_type = div().setParseAction(withClass(withAttribute.ANY_VALUE))
        div_expr = div_any_type + SkipTo(div | div_end)("body")
        for div_header in div_expr.searchString(html):
            print(div_header.body)

    prints::

        1 4 0 1 0

        1 4 0 1 0
        1,3 2,3 1,1
    """
    classattr = "%s:class" % namespace if namespace else "class"
    return withAttribute(**{classattr: classname})

opAssoc = SimpleNamespace()
opAssoc.LEFT = object()
opAssoc.RIGHT = object()

def infixNotation(baseExpr, opList, lpar=Suppress('('), rpar=Suppress(')')):
    """Helper method for constructing grammars of expressions made up of
    operators working in a precedence hierarchy.  Operators may be unary
    or binary, left- or right-associative.  Parse actions can also be
    attached to operator expressions. The generated parser will also
    recognize the use of parentheses to override operator precedences
    (see example below).

    Note: if you define a deep operator list, you may see performance
    issues when using infixNotation. See
    :class:`ParserElement.enablePackrat` for a mechanism to potentially
    improve your parser performance.

    Parameters:
     - baseExpr - expression representing the most basic element for the
       nested
     - opList - list of tuples, one for each operator precedence level
       in the expression grammar; each tuple is of the form ``(opExpr,
       numTerms, rightLeftAssoc, parseAction)``, where:

       - opExpr is the pyparsing expression for the operator; may also
         be a string, which will be converted to a Literal; if numTerms
         is 3, opExpr is a tuple of two expressions, for the two
         operators separating the 3 terms
       - numTerms is the number of terms for this operator (must be 1,
         2, or 3)
       - rightLeftAssoc is the indicator whether the operator is right
         or left associative, using the pyparsing-defined constants
         ``opAssoc.RIGHT`` and ``opAssoc.LEFT``.
       - parseAction is the parse action to be associated with
         expressions matching this operator expression (the parse action
         tuple member may be omitted); if the parse action is passed
         a tuple or list of functions, this is equivalent to calling
         ``setParseAction(*fn)``
         (:class:`ParserElement.setParseAction`)
     - lpar - expression for matching left-parentheses
       (default= ``Suppress('(')``)
     - rpar - expression for matching right-parentheses
       (default= ``Suppress(')')``)

    Example::

        # simple example of four-function arithmetic with ints and
        # variable names
        integer = pyparsing_common.signed_integer
        varname = pyparsing_common.identifier

        arith_expr = infixNotation(integer | varname,
            [
            ('-', 1, opAssoc.RIGHT),
            (oneOf('* /'), 2, opAssoc.LEFT),
            (oneOf('+ -'), 2, opAssoc.LEFT),
            ])

        arith_expr.runTests('''
            5+3*6
            (5+3)*6
            -2--11
            ''', fullDump=False)

    prints::

        5+3*6
        [[5, '+', [3, '*', 6]]]

        (5+3)*6
        [[[5, '+', 3], '*', 6]]

        -2--11
        [[['-', 2], '-', ['-', 11]]]
    """
    # captive version of FollowedBy that does not do parse actions or capture results names
    class _FB(FollowedBy):
        def parseImpl(self, instring, loc, doActions=True):
            self.expr.tryParse(instring, loc)
            return loc, []

    ret = Forward()
    lastExpr = baseExpr | (lpar + ret + rpar)
    for i, operDef in enumerate(opList):
        opExpr, arity, rightLeftAssoc, pa = (operDef + (None, ))[:4]
        termName = "%s term" % opExpr if arity < 3 else "%s%s term" % opExpr
        if arity == 3:
            if opExpr is None or len(opExpr) != 2:
                raise ValueError(
                    "if numterms=3, opExpr must be a tuple or list of two expressions")
            opExpr1, opExpr2 = opExpr
        thisExpr = Forward().setName(termName)
        if rightLeftAssoc == opAssoc.LEFT:
            if arity == 1:
                matchExpr = _FB(lastExpr + opExpr) + Group(lastExpr + OneOrMore(opExpr))
            elif arity == 2:
                if opExpr is not None:
                    matchExpr = _FB(lastExpr + opExpr + lastExpr) + Group(lastExpr + OneOrMore(opExpr + lastExpr))
                else:
                    matchExpr = _FB(lastExpr + lastExpr) + Group(lastExpr + OneOrMore(lastExpr))
            elif arity == 3:
                matchExpr = (_FB(lastExpr + opExpr1 + lastExpr + opExpr2 + lastExpr)
                             + Group(lastExpr + OneOrMore(opExpr1 + lastExpr + opExpr2 + lastExpr)))
            else:
                raise ValueError("operator must be unary (1), binary (2), or ternary (3)")
        elif rightLeftAssoc == opAssoc.RIGHT:
            if arity == 1:
                # try to avoid LR with this extra test
                if not isinstance(opExpr, Optional):
                    opExpr = Optional(opExpr)
                matchExpr = _FB(opExpr.expr + thisExpr) + Group(opExpr + thisExpr)
            elif arity == 2:
                if opExpr is not None:
                    matchExpr = _FB(lastExpr + opExpr + thisExpr) + Group(lastExpr + OneOrMore(opExpr + thisExpr))
                else:
                    matchExpr = _FB(lastExpr + thisExpr) + Group(lastExpr + OneOrMore(thisExpr))
            elif arity == 3:
                matchExpr = (_FB(lastExpr + opExpr1 + thisExpr + opExpr2 + thisExpr)
                             + Group(lastExpr + opExpr1 + thisExpr + opExpr2 + thisExpr))
            else:
                raise ValueError("operator must be unary (1), binary (2), or ternary (3)")
        else:
            raise ValueError("operator must indicate right or left associativity")
        if pa:
            if isinstance(pa, (tuple, list)):
                matchExpr.setParseAction(*pa)
            else:
                matchExpr.setParseAction(pa)
        thisExpr <<= (matchExpr.setName(termName) | lastExpr)
        lastExpr = thisExpr
    ret <<= lastExpr
    return ret

operatorPrecedence = infixNotation
"""(Deprecated) Former name of :class:`infixNotation`, will be
dropped in a future release."""

dblQuotedString = Combine(Regex(r'"(?:[^"\n\r\\]|(?:"")|(?:\\(?:[^x]|x[0-9a-fA-F]+)))*') + '"').setName("string enclosed in double quotes")
sglQuotedString = Combine(Regex(r"'(?:[^'\n\r\\]|(?:'')|(?:\\(?:[^x]|x[0-9a-fA-F]+)))*") + "'").setName("string enclosed in single quotes")
quotedString = Combine(Regex(r'"(?:[^"\n\r\\]|(?:"")|(?:\\(?:[^x]|x[0-9a-fA-F]+)))*') + '"'
                       | Regex(r"'(?:[^'\n\r\\]|(?:'')|(?:\\(?:[^x]|x[0-9a-fA-F]+)))*") + "'").setName("quotedString using single or double quotes")
unicodeString = Combine(_L('u') + quotedString.copy()).setName("unicode string literal")

def nestedExpr(opener="(", closer=")", content=None, ignoreExpr=quotedString.copy()):
    """Helper method for defining nested lists enclosed in opening and
    closing delimiters ("(" and ")" are the default).

    Parameters:
     - opener - opening character for a nested list
       (default= ``"("``); can also be a pyparsing expression
     - closer - closing character for a nested list
       (default= ``")"``); can also be a pyparsing expression
     - content - expression for items within the nested lists
       (default= ``None``)
     - ignoreExpr - expression for ignoring opening and closing
       delimiters (default= :class:`quotedString`)

    If an expression is not provided for the content argument, the
    nested expression will capture all whitespace-delimited content
    between delimiters as a list of separate values.

    Use the ``ignoreExpr`` argument to define expressions that may
    contain opening or closing characters that should not be treated as
    opening or closing characters for nesting, such as quotedString or
    a comment expression.  Specify multiple expressions using an
    :class:`Or` or :class:`MatchFirst`. The default is
    :class:`quotedString`, but if no expressions are to be ignored, then
    pass ``None`` for this argument.

    Example::

        data_type = oneOf("void int short long char float double")
        decl_data_type = Combine(data_type + Optional(Word('*')))
        ident = Word(alphas+'_', alphanums+'_')
        number = pyparsing_common.number
        arg = Group(decl_data_type + ident)
        LPAR, RPAR = map(Suppress, "()")

        code_body = nestedExpr('{', '}', ignoreExpr=(quotedString | cStyleComment))

        c_function = (decl_data_type("type")
                      + ident("name")
                      + LPAR + Optional(delimitedList(arg), [])("args") + RPAR
                      + code_body("body"))
        c_function.ignore(cStyleComment)

        source_code = '''
            int is_odd(int x) {
                return (x%2);
            }

            int dec_to_hex(char hchar) {
                if (hchar >= '0' && hchar <= '9') {
                    return (ord(hchar)-ord('0'));
                } else {
                    return (10+ord(hchar)-ord('A'));
                }
            }
        '''
        for func in c_function.searchString(source_code):
            print("%(name)s (%(type)s) args: %(args)s" % func)


    prints::

        is_odd (int) args: [['int', 'x']]
        dec_to_hex (int) args: [['char', 'hchar']]
    """
    if opener == closer:
        raise ValueError("opening and closing strings cannot be the same")
    if content is None:
        if isinstance(opener, basestring) and isinstance(closer, basestring):
            if len(opener) == 1 and len(closer) == 1:
                if ignoreExpr is not None:
                    content = (Combine(OneOrMore(~ignoreExpr
                                                 + CharsNotIn(opener
                                                              + closer
                                                              + ParserElement.DEFAULT_WHITE_CHARS, exact=1)
                                                 )
                                       ).setParseAction(lambda t: t[0].strip()))
                else:
                    content = (empty.copy() + CharsNotIn(opener
                                                         + closer
                                                         + ParserElement.DEFAULT_WHITE_CHARS
                                                         ).setParseAction(lambda t: t[0].strip()))
            else:
                if ignoreExpr is not None:
                    content = (Combine(OneOrMore(~ignoreExpr
                                                 + ~Literal(opener)
                                                 + ~Literal(closer)
                                                 + CharsNotIn(ParserElement.DEFAULT_WHITE_CHARS, exact=1))
                                       ).setParseAction(lambda t: t[0].strip()))
                else:
                    content = (Combine(OneOrMore(~Literal(opener)
                                                 + ~Literal(closer)
                                                 + CharsNotIn(ParserElement.DEFAULT_WHITE_CHARS, exact=1))
                                       ).setParseAction(lambda t: t[0].strip()))
        else:
            raise ValueError("opening and closing arguments must be strings if no content expression is given")
    ret = Forward()
    if ignoreExpr is not None:
        ret <<= Group(Suppress(opener) + ZeroOrMore(ignoreExpr | ret | content) + Suppress(closer))
    else:
        ret <<= Group(Suppress(opener) + ZeroOrMore(ret | content)  + Suppress(closer))
    ret.setName('nested %s%s expression' % (opener, closer))
    return ret

def indentedBlock(blockStatementExpr, indentStack, indent=True):
    """Helper method for defining space-delimited indentation blocks,
    such as those used to define block statements in Python source code.

    Parameters:

     - blockStatementExpr - expression defining syntax of statement that
       is repeated within the indented block
     - indentStack - list created by caller to manage indentation stack
       (multiple statementWithIndentedBlock expressions within a single
       grammar should share a common indentStack)
     - indent - boolean indicating whether block must be indented beyond
       the current level; set to False for block of left-most
       statements (default= ``True``)

    A valid block must contain at least one ``blockStatement``.

    Example::

        data = '''
        def A(z):
          A1
          B = 100
          G = A2
          A2
          A3
        B
        def BB(a,b,c):
          BB1
          def BBA():
            bba1
            bba2
            bba3
        C
        D
        def spam(x,y):
             def eggs(z):
                 pass
        '''


        indentStack = [1]
        stmt = Forward()

        identifier = Word(alphas, alphanums)
        funcDecl = ("def" + identifier + Group("(" + Optional(delimitedList(identifier)) + ")") + ":")
        func_body = indentedBlock(stmt, indentStack)
        funcDef = Group(funcDecl + func_body)

        rvalue = Forward()
        funcCall = Group(identifier + "(" + Optional(delimitedList(rvalue)) + ")")
        rvalue << (funcCall | identifier | Word(nums))
        assignment = Group(identifier + "=" + rvalue)
        stmt << (funcDef | assignment | identifier)

        module_body = OneOrMore(stmt)

        parseTree = module_body.parseString(data)
        parseTree.pprint()

    prints::

        [['def',
          'A',
          ['(', 'z', ')'],
          ':',
          [['A1'], [['B', '=', '100']], [['G', '=', 'A2']], ['A2'], ['A3']]],
         'B',
         ['def',
          'BB',
          ['(', 'a', 'b', 'c', ')'],
          ':',
          [['BB1'], [['def', 'BBA', ['(', ')'], ':', [['bba1'], ['bba2'], ['bba3']]]]]],
         'C',
         'D',
         ['def',
          'spam',
          ['(', 'x', 'y', ')'],
          ':',
          [[['def', 'eggs', ['(', 'z', ')'], ':', [['pass']]]]]]]
    """
    backup_stack = indentStack[:]

    def reset_stack():
        indentStack[:] = backup_stack

    def checkPeerIndent(s, l, t):
        if l >= len(s): return
        curCol = col(l, s)
        if curCol != indentStack[-1]:
            if curCol > indentStack[-1]:
                raise ParseException(s, l, "illegal nesting")
            raise ParseException(s, l, "not a peer entry")

    def checkSubIndent(s, l, t):
        curCol = col(l, s)
        if curCol > indentStack[-1]:
            indentStack.append(curCol)
        else:
            raise ParseException(s, l, "not a subentry")

    def checkUnindent(s, l, t):
        if l >= len(s): return
        curCol = col(l, s)
        if not(indentStack and curCol in indentStack):
            raise ParseException(s, l, "not an unindent")
        if curCol < indentStack[-1]:
            indentStack.pop()

    NL = OneOrMore(LineEnd().setWhitespaceChars("\t ").suppress(), stopOn=StringEnd())
    INDENT = (Empty() + Empty().setParseAction(checkSubIndent)).setName('INDENT')
    PEER   = Empty().setParseAction(checkPeerIndent).setName('')
    UNDENT = Empty().setParseAction(checkUnindent).setName('UNINDENT')
    if indent:
        smExpr = Group(Optional(NL)
                       + INDENT
                       + OneOrMore(PEER + Group(blockStatementExpr) + Optional(NL), stopOn=StringEnd())
                       + UNDENT)
    else:
        smExpr = Group(Optional(NL)
                       + OneOrMore(PEER + Group(blockStatementExpr) + Optional(NL), stopOn=StringEnd())
                       + UNDENT)
    smExpr.setFailAction(lambda a, b, c, d: reset_stack())
    blockStatementExpr.ignore(_bslash + LineEnd())
    return smExpr.setName('indented block')

alphas8bit = srange(r"[\0xc0-\0xd6\0xd8-\0xf6\0xf8-\0xff]")
punc8bit = srange(r"[\0xa1-\0xbf\0xd7\0xf7]")

anyOpenTag, anyCloseTag = makeHTMLTags(Word(alphas, alphanums + "_:").setName('any tag'))
_htmlEntityMap = dict(zip("gt lt amp nbsp quot apos".split(), '><& "\''))
commonHTMLEntity = Regex('&(?P<entity>' + '|'.join(_htmlEntityMap.keys()) +");").setName("common HTML entity")
def replaceHTMLEntity(t):
    """Helper parser action to replace common HTML entities with their special characters"""
    return _htmlEntityMap.get(t.entity)

# it's easy to get these comment structures wrong - they're very common, so may as well make them available
cStyleComment = Combine(Regex(r"/\*(?:[^*]|\*(?!/))*") + '*/').setName("C style comment")
"Comment of the form ``/* ... */``"

htmlComment = Regex(r"<!--[\s\S]*?-->").setName("HTML comment")
"Comment of the form ``<!-- ... -->``"

restOfLine = Regex(r".*").leaveWhitespace().setName("rest of line")
dblSlashComment = Regex(r"//(?:\\\n|[^\n])*").setName("// comment")
"Comment of the form ``// ... (to end of line)``"

cppStyleComment = Combine(Regex(r"/\*(?:[^*]|\*(?!/))*") + '*/' | dblSlashComment).setName("C++ style comment")
"Comment of either form :class:`cStyleComment` or :class:`dblSlashComment`"

javaStyleComment = cppStyleComment
"Same as :class:`cppStyleComment`"

pythonStyleComment = Regex(r"#.*").setName("Python style comment")
"Comment of the form ``# ... (to end of line)``"

_commasepitem = Combine(OneOrMore(Word(printables, excludeChars=',')
                                  + Optional(Word(" \t")
                                             + ~Literal(",") + ~LineEnd()))).streamline().setName("commaItem")
commaSeparatedList = delimitedList(Optional(quotedString.copy() | _commasepitem, default="")).setName("commaSeparatedList")
"""(Deprecated) Predefined expression of 1 or more printable words or
quoted strings, separated by commas.

This expression is deprecated in favor of :class:`pyparsing_common.comma_separated_list`.
"""

# some other useful expressions - using lower-case class name since we are really using this as a namespace
class pyparsing_common:
    """Here are some common low-level expressions that may be useful in
    jump-starting parser development:

     - numeric forms (:class:`integers<integer>`, :class:`reals<real>`,
       :class:`scientific notation<sci_real>`)
     - common :class:`programming identifiers<identifier>`
     - network addresses (:class:`MAC<mac_address>`,
       :class:`IPv4<ipv4_address>`, :class:`IPv6<ipv6_address>`)
     - ISO8601 :class:`dates<iso8601_date>` and
       :class:`datetime<iso8601_datetime>`
     - :class:`UUID<uuid>`
     - :class:`comma-separated list<comma_separated_list>`

    Parse actions:

     - :class:`convertToInteger`
     - :class:`convertToFloat`
     - :class:`convertToDate`
     - :class:`convertToDatetime`
     - :class:`stripHTMLTags`
     - :class:`upcaseTokens`
     - :class:`downcaseTokens`

    Example::

        pyparsing_common.number.runTests('''
            # any int or real number, returned as the appropriate type
            100
            -100
            +100
            3.14159
            6.02e23
            1e-12
            ''')

        pyparsing_common.fnumber.runTests('''
            # any int or real number, returned as float
            100
            -100
            +100
            3.14159
            6.02e23
            1e-12
            ''')

        pyparsing_common.hex_integer.runTests('''
            # hex numbers
            100
            FF
            ''')

        pyparsing_common.fraction.runTests('''
            # fractions
            1/2
            -3/4
            ''')

        pyparsing_common.mixed_integer.runTests('''
            # mixed fractions
            1
            1/2
            -3/4
            1-3/4
            ''')

        import uuid
        pyparsing_common.uuid.setParseAction(tokenMap(uuid.UUID))
        pyparsing_common.uuid.runTests('''
            # uuid
            12345678-1234-5678-1234-567812345678
            ''')

    prints::

        # any int or real number, returned as the appropriate type
        100
        [100]

        -100
        [-100]

        +100
        [100]

        3.14159
        [3.14159]

        6.02e23
        [6.02e+23]

        1e-12
        [1e-12]

        # any int or real number, returned as float
        100
        [100.0]

        -100
        [-100.0]

        +100
        [100.0]

        3.14159
        [3.14159]

        6.02e23
        [6.02e+23]

        1e-12
        [1e-12]

        # hex numbers
        100
        [256]

        FF
        [255]

        # fractions
        1/2
        [0.5]

        -3/4
        [-0.75]

        # mixed fractions
        1
        [1]

        1/2
        [0.5]

        -3/4
        [-0.75]

        1-3/4
        [1.75]

        # uuid
        12345678-1234-5678-1234-567812345678
        [UUID('12345678-1234-5678-1234-567812345678')]
    """

    convertToInteger = tokenMap(int)
    """
    Parse action for converting parsed integers to Python int
    """

    convertToFloat = tokenMap(float)
    """
    Parse action for converting parsed numbers to Python float
    """

    integer = Word(nums).setName("integer").setParseAction(convertToInteger)
    """expression that parses an unsigned integer, returns an int"""

    hex_integer = Word(hexnums).setName("hex integer").setParseAction(tokenMap(int, 16))
    """expression that parses a hexadecimal integer, returns an int"""

    signed_integer = Regex(r'[+-]?\d+').setName("signed integer").setParseAction(convertToInteger)
    """expression that parses an integer with optional leading sign, returns an int"""

    fraction = (signed_integer().setParseAction(convertToFloat) + '/' + signed_integer().setParseAction(convertToFloat)).setName("fraction")
    """fractional expression of an integer divided by an integer, returns a float"""
    fraction.addParseAction(lambda t: t[0]/t[-1])

    mixed_integer = (fraction | signed_integer + Optional(Optional('-').suppress() + fraction)).setName("fraction or mixed integer-fraction")
    """mixed integer of the form 'integer - fraction', with optional leading integer, returns float"""
    mixed_integer.addParseAction(sum)

    real = Regex(r'[+-]?(?:\d+\.\d*|\.\d+)').setName("real number").setParseAction(convertToFloat)
    """expression that parses a floating point number and returns a float"""

    sci_real = Regex(r'[+-]?(?:\d+(?:[eE][+-]?\d+)|(?:\d+\.\d*|\.\d+)(?:[eE][+-]?\d+)?)').setName("real number with scientific notation").setParseAction(convertToFloat)
    """expression that parses a floating point number with optional
    scientific notation and returns a float"""

    # streamlining this expression makes the docs nicer-looking
    number = (sci_real | real | signed_integer).streamline()
    """any numeric expression, returns the corresponding Python type"""

    fnumber = Regex(r'[+-]?\d+\.?\d*([eE][+-]?\d+)?').setName("fnumber").setParseAction(convertToFloat)
    """any int or real number, returned as float"""

    identifier = Word(alphas + '_', alphanums + '_').setName("identifier")
    """typical code identifier (leading alpha or '_', followed by 0 or more alphas, nums, or '_')"""

    ipv4_address = Regex(r'(25[0-5]|2[0-4][0-9]|1?[0-9]{1,2})(\.(25[0-5]|2[0-4][0-9]|1?[0-9]{1,2})){3}').setName("IPv4 address")
    "IPv4 address (``0.0.0.0 - 255.255.255.255``)"

    _ipv6_part = Regex(r'[0-9a-fA-F]{1,4}').setName("hex_integer")
    _full_ipv6_address = (_ipv6_part + (':' + _ipv6_part) * 7).setName("full IPv6 address")
    _short_ipv6_address = (Optional(_ipv6_part + (':' + _ipv6_part) * (0, 6))
                           + "::"
                           + Optional(_ipv6_part + (':' + _ipv6_part) * (0, 6))
                           ).setName("short IPv6 address")
    _short_ipv6_address.addCondition(lambda t: sum(1 for tt in t if pyparsing_common._ipv6_part.matches(tt)) < 8)
    _mixed_ipv6_address = ("::ffff:" + ipv4_address).setName("mixed IPv6 address")
    ipv6_address = Combine((_full_ipv6_address | _mixed_ipv6_address | _short_ipv6_address).setName("IPv6 address")).setName("IPv6 address")
    "IPv6 address (long, short, or mixed form)"

    mac_address = Regex(r'[0-9a-fA-F]{2}([:.-])[0-9a-fA-F]{2}(?:\1[0-9a-fA-F]{2}){4}').setName("MAC address")
    "MAC address xx:xx:xx:xx:xx (may also have '-' or '.' delimiters)"

    @staticmethod
    def convertToDate(fmt="%Y-%m-%d"):
        """
        Helper to create a parse action for converting parsed date string to Python datetime.date

        Params -
         - fmt - format to be passed to datetime.strptime (default= ``"%Y-%m-%d"``)

        Example::

            date_expr = pyparsing_common.iso8601_date.copy()
            date_expr.setParseAction(pyparsing_common.convertToDate())
            print(date_expr.parseString("1999-12-31"))

        prints::

            [datetime.date(1999, 12, 31)]
        """
        def cvt_fn(s, l, t):
            try:
                return datetime.strptime(t[0], fmt).date()
            except ValueError as ve:
                raise ParseException(s, l, str(ve))
        return cvt_fn

    @staticmethod
    def convertToDatetime(fmt="%Y-%m-%dT%H:%M:%S.%f"):
        """Helper to create a parse action for converting parsed
        datetime string to Python datetime.datetime

        Params -
         - fmt - format to be passed to datetime.strptime (default= ``"%Y-%m-%dT%H:%M:%S.%f"``)

        Example::

            dt_expr = pyparsing_common.iso8601_datetime.copy()
            dt_expr.setParseAction(pyparsing_common.convertToDatetime())
            print(dt_expr.parseString("1999-12-31T23:59:59.999"))

        prints::

            [datetime.datetime(1999, 12, 31, 23, 59, 59, 999000)]
        """
        def cvt_fn(s, l, t):
            try:
                return datetime.strptime(t[0], fmt)
            except ValueError as ve:
                raise ParseException(s, l, str(ve))
        return cvt_fn

    iso8601_date = Regex(r'(?P<year>\d{4})(?:-(?P<month>\d\d)(?:-(?P<day>\d\d))?)?').setName("ISO8601 date")
    "ISO8601 date (``yyyy-mm-dd``)"

    iso8601_datetime = Regex(r'(?P<year>\d{4})-(?P<month>\d\d)-(?P<day>\d\d)[T ](?P<hour>\d\d):(?P<minute>\d\d)(:(?P<second>\d\d(\.\d*)?)?)?(?P<tz>Z|[+-]\d\d:?\d\d)?').setName("ISO8601 datetime")
    "ISO8601 datetime (``yyyy-mm-ddThh:mm:ss.s(Z|+-00:00)``) - trailing seconds, milliseconds, and timezone optional; accepts separating ``'T'`` or ``' '``"

    uuid = Regex(r'[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}').setName("UUID")
    "UUID (``xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx``)"

    _html_stripper = anyOpenTag.suppress() | anyCloseTag.suppress()
    @staticmethod
    def stripHTMLTags(s, l, tokens):
        """Parse action to remove HTML tags from web page HTML source

        Example::

            # strip HTML links from normal text
            text = '<td>More info at the <a href="https://github.com/pyparsing/pyparsing/wiki">pyparsing</a> wiki page</td>'
            td, td_end = makeHTMLTags("TD")
            table_text = td + SkipTo(td_end).setParseAction(pyparsing_common.stripHTMLTags)("body") + td_end
            print(table_text.parseString(text).body)

        Prints::

            More info at the pyparsing wiki page
        """
        return pyparsing_common._html_stripper.transformString(tokens[0])

    _commasepitem = Combine(OneOrMore(~Literal(",")
                                      + ~LineEnd()
                                      + Word(printables, excludeChars=',')
                                      + Optional(White(" \t")))).streamline().setName("commaItem")
    comma_separated_list = delimitedList(Optional(quotedString.copy()
                                                  | _commasepitem, default='')
                                         ).setName("comma separated list")
    """Predefined expression of 1 or more printable words or quoted strings, separated by commas."""

    upcaseTokens = staticmethod(tokenMap(lambda t: _ustr(t).upper()))
    """Parse action to convert tokens to upper case."""

    downcaseTokens = staticmethod(tokenMap(lambda t: _ustr(t).lower()))
    """Parse action to convert tokens to lower case."""


class _lazyclassproperty(object):
    def __init__(self, fn):
        self.fn = fn
        self.__doc__ = fn.__doc__
        self.__name__ = fn.__name__

    def __get__(self, obj, cls):
        if cls is None:
            cls = type(obj)
        if not hasattr(cls, '_intern') or any(cls._intern is getattr(superclass, '_intern', [])
                                              for superclass in cls.__mro__[1:]):
            cls._intern = {}
        attrname = self.fn.__name__
        if attrname not in cls._intern:
            cls._intern[attrname] = self.fn(cls)
        return cls._intern[attrname]


class unicode_set(object):
    """
    A set of Unicode characters, for language-specific strings for
    ``alphas``, ``nums``, ``alphanums``, and ``printables``.
    A unicode_set is defined by a list of ranges in the Unicode character
    set, in a class attribute ``_ranges``, such as::

        _ranges = [(0x0020, 0x007e), (0x00a0, 0x00ff),]

    A unicode set can also be defined using multiple inheritance of other unicode sets::

        class CJK(Chinese, Japanese, Korean):
            pass
    """
    _ranges = []

    @classmethod
    def _get_chars_for_ranges(cls):
        ret = []
        for cc in cls.__mro__:
            if cc is unicode_set:
                break
            for rr in cc._ranges:
                ret.extend(range(rr[0], rr[-1] + 1))
        return [unichr(c) for c in sorted(set(ret))]

    @_lazyclassproperty
    def printables(cls):
        "all non-whitespace characters in this range"
        return u''.join(filterfalse(unicode.isspace, cls._get_chars_for_ranges()))

    @_lazyclassproperty
    def alphas(cls):
        "all alphabetic characters in this range"
        return u''.join(filter(unicode.isalpha, cls._get_chars_for_ranges()))

    @_lazyclassproperty
    def nums(cls):
        "all numeric digit characters in this range"
        return u''.join(filter(unicode.isdigit, cls._get_chars_for_ranges()))

    @_lazyclassproperty
    def alphanums(cls):
        "all alphanumeric characters in this range"
        return cls.alphas + cls.nums


class pyparsing_unicode(unicode_set):
    """
    A namespace class for defining common language unicode_sets.
    """
    _ranges = [(32, sys.maxunicode)]

    class Latin1(unicode_set):
        "Unicode set for Latin-1 Unicode Character Range"
        _ranges = [(0x0020, 0x007e), (0x00a0, 0x00ff),]

    class LatinA(unicode_set):
        "Unicode set for Latin-A Unicode Character Range"
        _ranges = [(0x0100, 0x017f),]

    class LatinB(unicode_set):
        "Unicode set for Latin-B Unicode Character Range"
        _ranges = [(0x0180, 0x024f),]

    class Greek(unicode_set):
        "Unicode set for Greek Unicode Character Ranges"
        _ranges = [
            (0x0370, 0x03ff), (0x1f00, 0x1f15), (0x1f18, 0x1f1d), (0x1f20, 0x1f45), (0x1f48, 0x1f4d),
            (0x1f50, 0x1f57), (0x1f59,), (0x1f5b,), (0x1f5d,), (0x1f5f, 0x1f7d), (0x1f80, 0x1fb4), (0x1fb6, 0x1fc4),
            (0x1fc6, 0x1fd3), (0x1fd6, 0x1fdb), (0x1fdd, 0x1fef), (0x1ff2, 0x1ff4), (0x1ff6, 0x1ffe),
        ]

    class Cyrillic(unicode_set):
        "Unicode set for Cyrillic Unicode Character Range"
        _ranges = [(0x0400, 0x04ff)]

    class Chinese(unicode_set):
        "Unicode set for Chinese Unicode Character Range"
        _ranges = [(0x4e00, 0x9fff), (0x3000, 0x303f),]

    class Japanese(unicode_set):
        "Unicode set for Japanese Unicode Character Range, combining Kanji, Hiragana, and Katakana ranges"
        _ranges = []

        class Kanji(unicode_set):
            "Unicode set for Kanji Unicode Character Range"
            _ranges = [(0x4E00, 0x9Fbf), (0x3000, 0x303f),]

        class Hiragana(unicode_set):
            "Unicode set for Hiragana Unicode Character Range"
            _ranges = [(0x3040, 0x309f),]

        class Katakana(unicode_set):
            "Unicode set for Katakana  Unicode Character Range"
            _ranges = [(0x30a0, 0x30ff),]

    class Korean(unicode_set):
        "Unicode set for Korean Unicode Character Range"
        _ranges = [(0xac00, 0xd7af), (0x1100, 0x11ff), (0x3130, 0x318f), (0xa960, 0xa97f), (0xd7b0, 0xd7ff), (0x3000, 0x303f),]

    class CJK(Chinese, Japanese, Korean):
        "Unicode set for combined Chinese, Japanese, and Korean (CJK) Unicode Character Range"
        pass

    class Thai(unicode_set):
        "Unicode set for Thai Unicode Character Range"
        _ranges = [(0x0e01, 0x0e3a), (0x0e3f, 0x0e5b),]

    class Arabic(unicode_set):
        "Unicode set for Arabic Unicode Character Range"
        _ranges = [(0x0600, 0x061b), (0x061e, 0x06ff), (0x0700, 0x077f),]

    class Hebrew(unicode_set):
        "Unicode set for Hebrew Unicode Character Range"
        _ranges = [(0x0590, 0x05ff),]

    class Devanagari(unicode_set):
        "Unicode set for Devanagari Unicode Character Range"
        _ranges = [(0x0900, 0x097f), (0xa8e0, 0xa8ff)]

pyparsing_unicode.Japanese._ranges = (pyparsing_unicode.Japanese.Kanji._ranges
                                      + pyparsing_unicode.Japanese.Hiragana._ranges
                                      + pyparsing_unicode.Japanese.Katakana._ranges)

# define ranges in language character sets
if PY_3:
    setattr(pyparsing_unicode, u"العربية", pyparsing_unicode.Arabic)
    setattr(pyparsing_unicode, u"中文", pyparsing_unicode.Chinese)
    setattr(pyparsing_unicode, u"кириллица", pyparsing_unicode.Cyrillic)
    setattr(pyparsing_unicode, u"Ελληνικά", pyparsing_unicode.Greek)
    setattr(pyparsing_unicode, u"עִברִית", pyparsing_unicode.Hebrew)
    setattr(pyparsing_unicode, u"日本語", pyparsing_unicode.Japanese)
    setattr(pyparsing_unicode.Japanese, u"漢字", pyparsing_unicode.Japanese.Kanji)
    setattr(pyparsing_unicode.Japanese, u"カタカナ", pyparsing_unicode.Japanese.Katakana)
    setattr(pyparsing_unicode.Japanese, u"ひらがな", pyparsing_unicode.Japanese.Hiragana)
    setattr(pyparsing_unicode, u"한국어", pyparsing_unicode.Korean)
    setattr(pyparsing_unicode, u"ไทย", pyparsing_unicode.Thai)
    setattr(pyparsing_unicode, u"देवनागरी", pyparsing_unicode.Devanagari)


class pyparsing_test:
    """
    namespace class for classes useful in writing unit tests
    """

    class reset_pyparsing_context:
        """
        Context manager to be used when writing unit tests that modify pyparsing config values:
         - packrat parsing
         - default whitespace characters.
         - default keyword characters
         - literal string auto-conversion class
         - __diag__ settings

        Example:
            with reset_pyparsing_context():
                # test that literals used to construct a grammar are automatically suppressed
                ParserElement.inlineLiteralsUsing(Suppress)

                term = Word(alphas) | Word(nums)
                group = Group('(' + term[...] + ')')

                # assert that the '()' characters are not included in the parsed tokens
                self.assertParseAndCheckLisst(group, "(abc 123 def)", ['abc', '123', 'def'])

            # after exiting context manager, literals are converted to Literal expressions again
        """

        def __init__(self):
            self._save_context = {}

        def save(self):
            self._save_context["default_whitespace"] = ParserElement.DEFAULT_WHITE_CHARS
            self._save_context["default_keyword_chars"] = Keyword.DEFAULT_KEYWORD_CHARS
            self._save_context[
                "literal_string_class"
            ] = ParserElement._literalStringClass
            self._save_context["packrat_enabled"] = ParserElement._packratEnabled
            self._save_context["packrat_parse"] = ParserElement._parse
            self._save_context["__diag__"] = {
                name: getattr(__diag__, name) for name in __diag__._all_names
            }
            self._save_context["__compat__"] = {
                "collect_all_And_tokens": __compat__.collect_all_And_tokens
            }
            return self

        def restore(self):
            # reset pyparsing global state
            if (
                ParserElement.DEFAULT_WHITE_CHARS
                != self._save_context["default_whitespace"]
            ):
                ParserElement.setDefaultWhitespaceChars(
                    self._save_context["default_whitespace"]
                )
            Keyword.DEFAULT_KEYWORD_CHARS = self._save_context["default_keyword_chars"]
            ParserElement.inlineLiteralsUsing(
                self._save_context["literal_string_class"]
            )
            for name, value in self._save_context["__diag__"].items():
                setattr(__diag__, name, value)
            ParserElement._packratEnabled = self._save_context["packrat_enabled"]
            ParserElement._parse = self._save_context["packrat_parse"]
            __compat__.collect_all_And_tokens = self._save_context["__compat__"]

        def __enter__(self):
            return self.save()

        def __exit__(self, *args):
            return self.restore()

    class TestParseResultsAsserts:
        """
        A mixin class to add parse results assertion methods to normal unittest.TestCase classes.
        """
        def assertParseResultsEquals(
            self, result, expected_list=None, expected_dict=None, msg=None
        ):
            """
            Unit test assertion to compare a ParseResults object with an optional expected_list,
            and compare any defined results names with an optional expected_dict.
            """
            if expected_list is not None:
                self.assertEqual(expected_list, result.asList(), msg=msg)
            if expected_dict is not None:
                self.assertEqual(expected_dict, result.asDict(), msg=msg)

        def assertParseAndCheckList(
            self, expr, test_string, expected_list, msg=None, verbose=True
        ):
            """
            Convenience wrapper assert to test a parser element and input string, and assert that
            the resulting ParseResults.asList() is equal to the expected_list.
            """
            result = expr.parseString(test_string, parseAll=True)
            if verbose:
                print(result.dump())
            self.assertParseResultsEquals(result, expected_list=expected_list, msg=msg)

        def assertParseAndCheckDict(
            self, expr, test_string, expected_dict, msg=None, verbose=True
        ):
            """
            Convenience wrapper assert to test a parser element and input string, and assert that
            the resulting ParseResults.asDict() is equal to the expected_dict.
            """
            result = expr.parseString(test_string, parseAll=True)
            if verbose:
                print(result.dump())
            self.assertParseResultsEquals(result, expected_dict=expected_dict, msg=msg)

        def assertRunTestResults(
            self, run_tests_report, expected_parse_results=None, msg=None
        ):
            """
            Unit test assertion to evaluate output of ParserElement.runTests(). If a list of
            list-dict tuples is given as the expected_parse_results argument, then these are zipped
            with the report tuples returned by runTests and evaluated using assertParseResultsEquals.
            Finally, asserts that the overall runTests() success value is True.

            :param run_tests_report: tuple(bool, [tuple(str, ParseResults or Exception)]) returned from runTests
            :param expected_parse_results (optional): [tuple(str, list, dict, Exception)]
            """
            run_test_success, run_test_results = run_tests_report

            if expected_parse_results is not None:
                merged = [
                    (rpt[0], rpt[1], expected)
                    for rpt, expected in zip(run_test_results, expected_parse_results)
                ]
                for test_string, result, expected in merged:
                    # expected should be a tuple containing a list and/or a dict or an exception,
                    # and optional failure message string
                    # an empty tuple will skip any result validation
                    fail_msg = next(
                        (exp for exp in expected if isinstance(exp, str)), None
                    )
                    expected_exception = next(
                        (
                            exp
                            for exp in expected
                            if isinstance(exp, type) and issubclass(exp, Exception)
                        ),
                        None,
                    )
                    if expected_exception is not None:
                        with self.assertRaises(
                            expected_exception=expected_exception, msg=fail_msg or msg
                        ):
                            if isinstance(result, Exception):
                                raise result
                    else:
                        expected_list = next(
                            (exp for exp in expected if isinstance(exp, list)), None
                        )
                        expected_dict = next(
                            (exp for exp in expected if isinstance(exp, dict)), None
                        )
                        if (expected_list, expected_dict) != (None, None):
                            self.assertParseResultsEquals(
                                result,
                                expected_list=expected_list,
                                expected_dict=expected_dict,
                                msg=fail_msg or msg,
                            )
                        else:
                            # warning here maybe?
                            print("no validation for {!r}".format(test_string))

            # do this last, in case some specific test results can be reported instead
            self.assertTrue(
                run_test_success, msg=msg if msg is not None else "failed runTests"
            )

        @contextmanager
        def assertRaisesParseException(self, exc_type=ParseException, msg=None):
            with self.assertRaises(exc_type, msg=msg):
                yield


if __name__ == "__main__":

    selectToken    = CaselessLiteral("select")
    fromToken      = CaselessLiteral("from")

    ident          = Word(alphas, alphanums + "_$")

    columnName     = delimitedList(ident, ".", combine=True).setParseAction(upcaseTokens)
    columnNameList = Group(delimitedList(columnName)).setName("columns")
    columnSpec     = ('*' | columnNameList)

    tableName      = delimitedList(ident, ".", combine=True).setParseAction(upcaseTokens)
    tableNameList  = Group(delimitedList(tableName)).setName("tables")

    simpleSQL      = selectToken("command") + columnSpec("columns") + fromToken + tableNameList("tables")

    # demo runTests method, including embedded comments in test string
    simpleSQL.runTests("""
        # '*' as column list and dotted table name
        select * from SYS.XYZZY

        # caseless match on "SELECT", and casts back to "select"
        SELECT * from XYZZY, ABC

        # list of column names, and mixed case SELECT keyword
        Select AA,BB,CC from Sys.dual

        # multiple tables
        Select A, B, C from Sys.dual, Table2

        # invalid SELECT keyword - should fail
        Xelect A, B, C from Sys.dual

        # incomplete command - should fail
        Select

        # invalid column name - should fail
        Select ^^^ frox Sys.dual

        """)

    pyparsing_common.number.runTests("""
        100
        -100
        +100
        3.14159
        6.02e23
        1e-12
        """)

    # any int or real number, returned as float
    pyparsing_common.fnumber.runTests("""
        100
        -100
        +100
        3.14159
        6.02e23
        1e-12
        """)

    pyparsing_common.hex_integer.runTests("""
        100
        FF
        """)

    import uuid
    pyparsing_common.uuid.setParseAction(tokenMap(uuid.UUID))
    pyparsing_common.uuid.runTests("""
        12345678-1234-5678-1234-567812345678
        """)
