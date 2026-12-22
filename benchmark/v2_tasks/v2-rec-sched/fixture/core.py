"""Scheduler helpers."""



def task_sort_key(task):
    return (int(task['seq']),)


def sort_tasks(tasks):
    return list(tasks)


def rotate_list(items, k):
    return list(items)


def has_cycle(edges):
    return False


def batch_size_limit(items, limit):
    return list(items)
