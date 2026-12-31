import os

from setuptools import setup

# Windows cannot create executable filenames containing a colon.
setup(entry_points={"console_scripts": [
    "dev=tool.dev:main",
    f"{'dev-prod' if os.name == 'nt' else 'dev:prod'}=tool.dev:production",
    "build=tool.build:main",
    "publish=tool.publish:main",
    "test=tool.test:main",
]})
