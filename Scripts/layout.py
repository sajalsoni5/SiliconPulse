"""Write Finder's icon view metadata on the mounted installer volume."""
import sys
from pathlib import Path

from ds_store import DSStore
from mac_alias import Alias

root = Path(sys.argv[1]).resolve()
background = Alias.for_file(str(root / ".background" / "install.tiff"))
with DSStore.open(str(root / ".DS_Store"), "w+") as store:
    store["."]["bwsp"] = dict(
        ShowStatusBar=False, ShowToolbar=False, ShowTabView=False,
        ContainerShowSidebar=False, ShowSidebar=False,
        WindowBounds="{{100, 80}, {1024, 640}}",
    )
    store["."]["icvp"] = dict(
        backgroundType=2, backgroundImageAlias=background.to_bytes(),
        backgroundColorRed=1.0, backgroundColorGreen=1.0, backgroundColorBlue=1.0,
        iconSize=128.0, textSize=16.0, labelOnBottom=True,
        gridOffsetX=0.0, gridOffsetY=0.0, gridSpacing=100.0,
        showItemInfo=False, showIconPreview=True, viewOptionsVersion=1,
        arrangeBy="none",
    )
    store["."]["vSrn"] = ("long", 1)
    store["."]["vstl"] = ("type", b"icnv")
    store["SiliconPulse.app"]["Iloc"] = (223, 416)
    store["Applications"]["Iloc"] = (801, 416)
