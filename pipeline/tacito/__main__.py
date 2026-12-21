import sys

from tacito import platforms, termination
from tacito.cli import main

platforms.use_utf8_streams()
with termination.exit_on_sigterm():
    sys.exit(main(sys.argv[1:]))
