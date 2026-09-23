"""Entry point for `python3 -m tools.archlint`."""

import sys

from tools.archlint.cli import main

if __name__ == "__main__":
    sys.exit(main())
