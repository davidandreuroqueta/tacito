import os
import sys

from tacito import config, files, platforms
from tacito.cli import main

platforms.use_utf8_streams()
files.keep_private()
files.close_to_others(os.path.expanduser(config.CONFIG_DIR))
sys.exit(main(sys.argv[1:]))
