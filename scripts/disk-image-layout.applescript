-- Copyright (C) 2026 Henrique Cícero
-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- Lays out the window of the mounted disk whose name is given. Finder keeps the layout in the .DS_Store
-- of the disk. The positions match the arrow and the plates in resources/macos/disk-image.svg.
on run {diskName}
	tell application "Finder"
		tell disk diskName
			open
			set current view of container window to icon view
			set toolbar visible of container window to false
			set statusbar visible of container window to false
			set bounds of container window to {200, 200, 860, 628}
			set options to icon view options of container window
			set arrangement of options to not arranged
			set icon size of options to 128
			set text size of options to 13
			set background picture of options to file ".background:background.tiff"
			-- Just below the window, for a Finder that shows hidden files.
			repeat with hiddenName in {".background", ".VolumeIcon.icns", ".fseventsd", ".DS_Store", ".Trashes"}
				try
					set position of item hiddenName to {330, 500}
				end try
			end repeat
			set position of item "Bloodshot.app" to {170, 200}
			set position of item "Applications" to {490, 200}
			close
			open
			delay 1
			close
		end tell
	end tell
end run
