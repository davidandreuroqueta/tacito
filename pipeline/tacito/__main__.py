import sys

from tacito import platforms
from tacito.cli import main

platforms.use_utf8_streams()
sys.exit(main(sys.argv[1:]))
