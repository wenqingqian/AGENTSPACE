"""Router helpers."""
from urllib.parse import unquote



def split_path(path):
    return str(path).split('/')


def match_pattern(pattern, path):
    return {} if pattern == path else None


def allowed_methods(routes, path):
    return []


def dispatch(routes, method, path):
    return None, {}


def decode_param(s):
    return s
