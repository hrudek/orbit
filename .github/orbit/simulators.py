#!/usr/bin/env python3
"""Print name|device type|runtime|platform for each simulator to screenshot.

The newest iPhone, an iPhone Duo when this Xcode has one, and the newest Apple Watch,
each on the newest runtime that supports it (the Duo has its own runtime).
"""
import json
import re
import sys

WANTED = (
    ('iphone', 'iOS', re.compile(r'^iPhone \d+( Pro)?$')),
    ('iphone-duo', 'iOS', re.compile(r'^iPhone Duo\b')),
    ('watch', 'watchOS', re.compile(r'^Apple Watch')),
)


def version(text):
    return tuple(int(part) for part in re.findall(r'\d+', text))


def choose(devicetypes, runtimes):
    chosen = []
    for name, platform, pattern in WANTED:
        candidates = sorted((runtime for runtime in runtimes
                             if runtime['isAvailable'] and runtime['platform'] == platform),
                            key=lambda item: version(item['version']), reverse=True)
        for runtime in candidates:
            supported = {item['identifier'] for item in runtime['supportedDeviceTypes']}
            types = [item for item in devicetypes
                     if pattern.search(item['name']) and item['identifier'] in supported]
            if types:
                best = max(types, key=lambda item: (version(item['name']), 'Pro' in item['name']))
                chosen.append(f'{name}|{best["identifier"]}|{runtime["identifier"]}|{platform}')
                break
    return chosen

if __name__ == '__main__':
    devicetypes = json.load(open(sys.argv[1]))['devicetypes']
    runtimes = json.load(open(sys.argv[2]))['runtimes']
    print('\n'.join(choose(devicetypes, runtimes)))
