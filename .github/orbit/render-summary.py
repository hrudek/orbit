"""Markdown job summary for widget renders: python3 render-summary.py <directory> <render output> [run id]."""
import re
import sys
from pathlib import Path

FAMILIES = ['systemSmall', 'systemMedium', 'systemLarge', 'accessoryCircular', 'accessoryRectangular', 'accessoryInline']


def text(value):
    """Untrusted names as literal Markdown text on one line."""
    return re.sub(r'([\\`*_{}\[\]()<>#+!|~-])', r'\\\1', ' '.join(value.splitlines()))


def summary(directory, output, run_id=None):
    where = 'in the artifact `widget-renders`' if run_id else f'in `{output}`'
    lines = [
        f'### Widget renders of {text(directory)}',
        '',
        f'PNGs at @3x with docs/fixtures/sample-data.json, and `contact-sheet.png` (`contact-sheet-2.png` and on for more than four manifests), {where}. '
        'Lock Screen families in the vibrant mode, `-fullColor` PNGs keep the colors' + (':' if run_id else '.'),
        *([f'`gh run download {run_id} -n widget-renders`'] if run_id else []),
        '',
        '| Manifest |' + ''.join(f' {family} |' for family in FAMILIES),
        '|---|' + '---|' * len(FAMILIES),
    ]
    for small in sorted(Path(output).glob('*-systemSmall.png')):
        name = small.name.removesuffix('-systemSmall.png')
        cells = ['yes' if (Path(output) / f'{name}-{family}.png').exists() else 'missing' for family in FAMILIES]
        lines.append(f'| {text(name)} |' + ''.join(f' {cell} |' for cell in cells))
    return '\n'.join(lines) + '\n'


if __name__ == '__main__':
    sys.stdout.write(summary(*sys.argv[1:]))
