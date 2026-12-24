"""The date a rights rule may act on: January 1 has come only when it has come
across the continental United States. The runners keep UTC, where the new year
starts at 4 p.m. Pacific on December 31, so a build that evening would release a
class of films whose copyright still had eight hours to run."""
import datetime as dt

PACIFIC = dt.timezone(dt.timedelta(hours=-8))


def us_today(now=None):
    return (now or dt.datetime.now(dt.timezone.utc)).astimezone(PACIFIC).date()
