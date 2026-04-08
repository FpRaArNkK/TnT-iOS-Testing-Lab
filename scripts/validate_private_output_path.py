#!/usr/bin/env python3

import argparse
import os
import unicodedata
from pathlib import Path


def folded(path: Path) -> str:
    return unicodedata.normalize("NFC", os.path.normpath(str(path))).casefold()


def is_inside_repository(repository: Path, output: Path) -> bool:
    repository = repository.resolve(strict=True)
    output = output.resolve(strict=False)
    repository_text = folded(repository)
    output_text = folded(output)
    if (
        output_text == repository_text
        or output_text.startswith(repository_text + os.sep)
    ):
        return True

    for ancestor in (output, *output.parents):
        try:
            if os.path.samefile(ancestor, repository):
                return True
        except OSError:
            continue
    return False


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--repository", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    output = args.output.resolve(strict=False)
    print(output)
    return 2 if is_inside_repository(args.repository, output) else 0


if __name__ == "__main__":
    raise SystemExit(main())
