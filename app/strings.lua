-- UI text, English only (another language would be a second table here, copied over English by
-- setLang).
--
-- L is one table for the whole run: setLang() copies the chosen language into it, so modules can
-- keep `local L = ctx.L` and still see a language change.

return function(ctx)

local STRINGS = {
  en = {
    games = "Games", apps = "Apps", favs = "Favourites", recentTab = "Recent", library = "Game Library", vitaGames = "Vita Games",
    libraryMeta = "%d games  ·  %d apps", app = "App", version = "Version",
    play = "Play", open = "Open", options = "Options", switchTab = "Switch tab", settings = "Settings",
    back = "Back", select = "Select", close = "Close", sort = "Sort", change = "Change",
    sortRecent = "Recently played", sortAZ = "A-Z", itemsCount = "%d items", itemsOne = "1 item", sortedBy = "Sorted by: %s",
    addFav = "Add to Favourites", removeFav = "Remove from Favourites", info = "Information",
    favAdded = "Added to Favourites", favRemoved = "Removed from Favourites", favCount = "%d favourites", favOne = "1 favourite",
    noFavs = "No favourites yet", noFavsHint = "Open Options on a game and choose Add to Favourites.",
    titleId = "Title ID", type = "Type", typeGame = "PS Vita game", typeApp = "Application",
    kind_ports = "Port", kind_games = "Homebrew game", kind_demos = "Demo", kind_emulators = "Emulator",
    kind_utilities = "Utility", kind_media = "Media",
    favourite = "Favourite", yes = "Yes", no = "No",
    language = "Language", clock = "Clock", clock24 = "24-hour", clock12 = "12-hour",
    artBg = "Game art background", homeItems = "Games on Home", all = "All",
    welcome = "Welcome screen", on = "On", off = "Off", about = "About",
    welcomeFirst = "Welcome", welcomeBack = "Welcome back", continue = "Continue",
    launchFailed = "Couldn't start it", agentWrongTitle = "Not started: the test meant another game", batteryLow = "Battery low: %d%%",
    errorTitle = "error", errorExit = "Press START to restart PVITA. Log: ",
    errorRecovered = "Something went wrong. Back to Home.",
    homebrewMeta = "Browse and install homebrew apps and games",

    -- [titles] strings: add below this line
    optCustomise = "Customise", custRename = "Rename", custIcon = "Change icon", custBg = "Change background",
    custRestore = "Restore original", custRenameTitle = "Name shown for this title",
    custPickIcon = "Choose an icon", custPickBg = "Choose a background", custUseOriginal = "Use the original",
    custNoImages = "No pictures yet. Copy PNG or JPG files to ux0:data/VitaHome/images, or take a screenshot.",
    custNoIcons = "No PNG pictures yet (an icon needs a PNG). Copy PNG files to ux0:data/VitaHome/images.",
    custIconHint = "The middle square is used", custRenamed = "Renamed", custNameRestored = "Original name restored",
    custIconSet = "Icon changed", custBgSet = "Background changed", custRestored = "Original restored",
    custBadImage = "This picture can't be read", custSaveFailed = "Couldn't save it",
    custBgOff = "Background changed (Game art background is off in Settings)", custLoading = "Loading...",
    optHide = "Hide", optUnhide = "Unhide", optMoveGames = "Move to Games", optMoveApps = "Move to Apps",
    optUninstall = "Uninstall",
    hiddenToast = "Hidden from Home and the Game Library", unhiddenToast = "No longer hidden",
    movedGames = "Moved to Games", movedApps = "Moved to Apps",
    uninstallAsk = "Uninstall it from this PS Vita?",
    uninstallBody = "It is removed the same way as when you delete it from the LiveArea. Its files "
      .. "in ux0:data are kept, and PVITA forgets its play stats. Back up its save data first "
      .. "if you want to keep it.",
    confirmCancel = "Cancel", uninstalling = "Uninstalling...", uninstalled = "Uninstalled",
    uninstallFailed = "Couldn't uninstall it",
    infoGroup = "Group", infoHidden = "%s (hidden)", infoLaunches = "Times played",
    infoLastPlayed = "Last played", infoPlayTime = "Play time",
    heroLastPlayed = "Last played: %s", heroPlayTime = "Play time \226\137\136 %s", heroPlayTimeExact = "Play time: %s",
    playEstimate = "\226\137\136 %s (estimate)", playHM = "%d h %d m", playM = "%d m",
    today = "Today", yesterday = "Yesterday", playedAt = "%s, %s",
    months = "Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec",

    -- [psp] strings: add below this line
    pspGames = "PSP games",
    pspTypeIso = "PSP game (ISO)", pspTypeCso = "PSP game (CSO)", pspTypeEboot = "PSP game (EBOOT)",
    pspTypePs1 = "PS1 game (EBOOT)", pspTypeBubble = "PSP game (Adrenaline bubble)",
    pspNoLauncher = "No PSP launcher installed",
    pspNoLauncherBody = "Starting %s directly needs an Adrenaline bubble (made with Adrenaline Bubble Manager) or RetroFlow Adrenaline Launcher. You can open Adrenaline and start the game from its menu.",
    pspOpenAdrenaline = "Open Adrenaline", pspCancel = "Cancel",
    pspNoAdrenaline = "Adrenaline is not installed",
    pspNoAdrenalineBody = "PSP games run in Adrenaline. Install Adrenaline, then try again.",
    pspMissing = "The game file is not there any more",
    pspBorrowPending = "A borrowed bubble was not put back (see log.txt)",

    -- [quick] strings: add below this line
    quickMenu = "Quick menu", cancel = "Cancel",
    qmHome = "Home", qmHomeDesc = "Back to the home screen",
    qmRecent = "Recently played", qmRecentDesc = "Press up to pick one", qmRecentNone = "Nothing played yet",
    qmPower = "Battery & storage", qmPowerDesc = "Read from the Vita just now",
    qmDownloads = "Downloads", qmDownloadsNone = "Nothing downloading. Games queued in PKGj show here.",
    qmDownloadsSome = "%d in the Vita's download queue", qmDownloadsMore = "%d in the Vita's download queue, %d more not shown",
    dlWaiting = "Waiting", dlDownloading = "Downloading", dlInstalling = "Installing", dlPaused = "Paused",
    dlUpdate = "%s (update)",
    qmWifi = "Wi-Fi", qmWifiOn = "On. Select to turn it off", qmWifiOff = "Off. Select to turn it on",
    qmWifiBlocked = "The Vita won't let it be switched right now", qmWifiNone = "Can't be switched from here",
    wifiTurnedOn = "Wi-Fi on", wifiTurnedOff = "Wi-Fi off", wifiFailed = "Couldn't switch Wi-Fi",
    wifiRestored = "Wi-Fi back on",
    qmWifiConnected = "Connected. Select to turn Wi-Fi off", qmWifiConnecting = "On, connecting... Select to turn Wi-Fi off",
    wifiReconnecting = "Reconnecting to Wi-Fi...", wifiReconnected = "Wi-Fi connected",
    qmSettingsDesc = "Language, clock, background art, motion and cache",
    qmPhotos = "Photos", qmMusic = "Music", qmVideo = "Video", qmTrophies = "Trophies",
    qmSysApp = "Opens the Vita's %s app",
    qmStandby = "Standby", qmStandbyDesc = "Put the Vita to sleep",
    qmPowerOff = "Power off", qmPowerOffDesc = "Turn the Vita off",
    qmRestart = "Restart", qmRestartDesc = "Restart the Vita",
    qmExit = "Exit to LiveArea", qmExitDesc = "Close PVITA",
    askStandby = "Put the Vita to sleep?", askStandbyBody = "Press the PS button to wake it.",
    askPowerOff = "Turn the Vita off?", askRestart = "Restart the Vita?",
    askCloseBody = "PVITA and any app left open will close.",
    battery = "Battery", charging = "Charging", onBattery = "On battery", unavailable = "Unavailable",
    memCard = "Memory card (ux0:)", storageFree = "%s free of %s",
    reduceMotion = "Reduce motion", rebuildCache = "Rebuild cache", rebuild = "Rebuild",
    rebuildAsk = "Rebuild the cache?",
    rebuildBody = "Clears the saved title list, art lookups and Homebrew catalogue, then scans again. Settings, favourites and history stay.",
    rebuilding = "Rebuilding...", rebuildDone = "Done: %d games, %d apps", rebuildBusy = "Busy, try again later",

    -- [library] strings: add below this line
    libSearch = "Search", libSearchTitle = "Search the Game Library", libResultsFor = "Results for \"%s\"",
    libClearSearch = "Clear search", libNoResults = "Nothing matches \"%s\"",
    libNoResultsHint = "Try another search, or clear it.", libEmpty = "Nothing here yet",
    libSortFilter = "Sort and filter", libSortBy = "Sort by", libShow = "Show",
    libSortPlayed = "Most played", libSortTime = "Play time", libPsp = "PSP", libPs1 = "PS1", libHidden = "Hidden",
    ports = "Ports",
    -- the Retro list (library.lua: the Menu panel, its header and rows)
    romOf = "%d of %d games", romFile = "File", romSortName = "Name", romSortRegion = "Region", romSortSize = "Size",
    romFilters = "Filters", romRegUs = "USA", romRegWorld = "World", romRegEu = "Europe", romRegJp = "Japan",
    romRegOther = "Other regions", romPlayedOnly = "Played games only", romViewHead = "View",
    romViewList = "List", romViewGrid = "Grid", romGameOptions = "Options for this game", menu = "Menu",
    romSearchDots = "Search...",

    -- [categories] strings: add below this line
    categories = "Categories", catOption = "Categories", catNew = "New category...",
    catNewTitle = "Name the new category", catRenameTitle = "Rename the category",
    catAdded = "Added to %s", catRemoved = "Removed from %s", catNotSaved = "Couldn't save the categories",
    catTooMany = "%d categories at most", catNameTaken = "There is a category with that name",
    custom = "Custom", catRename = "Rename", catMoveUp = "Move up", catMoveDown = "Move down",
    catDelete = "Delete", catDeleteAsk = "Delete this category?", catDeleting = "Deleting...",
    catDeleteBody = "Its %d titles stay installed; only the category goes.",
    catDeleteBodyOne = "Its title stays installed; only the category goes.",
    catDeleted = "%s deleted", catCount = "%d categories", catOne = "1 category",
    catNoneYet = "No categories yet", catHowTo = "Open Options on a game and choose Categories.",
    catEmpty = "Nothing in this category yet", catEmptyHint = "Open Options on a game and choose Categories.",

    -- [roms] strings: add below this line
    retro = "Retro", romSystemMeta = "%d games  ·  %s", romNoEmu = "Emulator needed",
    romNoEmuBody = "Install %s to play %s games. Homebrew may have it; you can also install a VPK yourself.",
    romOr = "%s or %s", romOpenStore = "Homebrew", romMissing = "This game is no longer on the memory card",
    romAmpersand = "%s can't open a file with & in its name. Rename it, or choose another emulator in Options.",
    romEmulator = "Emulator", romEmulators = "Retro emulators", romAuto = "Auto (%s)", romAutoShort = "Auto",
    romSystemDefault = "As the system (%s)", romNotInstalled = "(not here)", romAllSystems = "All systems",
    romSystem = "System", romGames = "%d games", romGame = "1 game", romEmulatorIs = "Emulator: %s",
    romNeedsBios = "%s needs the BIOS file %s in %s. Add it, or choose another emulator in Options.",
    romGetCovers = "Get covers (%s)", romCoversAll = "Get all covers", romCoversIdle = "Get covers while idle: %s",
    romCoversStart = "Getting covers for %d %s games", romCoversNone = "Every %s game here has a cover",
    romCoversDone = "Covers: %d found, %d not found", romCoversNoNet = "No network. Turn on Wi-Fi, then try again.",
    romCoversFailed = "Couldn't get covers. Try again later.",
    romCoversStartAll = "Getting covers for %d games", romCoversNoneAll = "Every game here has a cover",
    ctlTitle = "Controls", ctlDpad = "D-pad", ctlLStick = "Left stick", ctlSticks = "Sticks", ctlCross = "Cross",
    ctlSelect = "Select", ctlTriangle = "Triangle", ctlL = "L", ctlR = "R", ctlLR = "L / R",
    ctlJoystick = "Joystick", ctlFire = "Fire", ctlFireClick = "Fire, or left click", ctlMouse = "Mouse",
    ctlStMouse = "Mouse (in mouse mode)", ctlStToggle = "Switch mouse / joystick", ctlKeyboard = "Keyboard on screen",
    ctlKeyPage = "Next keyboard page", ctlStatus = "Status bar", ctlClicks = "Left / right click", ctlSpace = "Space",
    ctlMenuKeys = "L+R+Start+Select", ctlMenu = "RetroArch menu", ctlMenuDisks = "RetroArch menu (change disks)",
    ctlDesktop = "Desktop", ctlOpenProg = "Open drive A, then %s",
    ctlCircle = "Circle", ctlSquare = "Square", ctlStart = "Start", ctlPs = "PS button", ctlButtons = "Buttons",
    ctlTurbo = "%s (turbo)", ctlE4vPs = "Resume or quit the game", ctlE4vUnknown = "As set in Emu4Vita++ (start a game once)",
    ctlLaunchDesktop = "This game stops at the desktop: open drive A, then %s",
    ctlLaunchHow = "Select: mouse mode  ·  left stick: move  ·  Cross twice: open",
  },
}

local L = {}

-- Copy one language into L (English for anything it lacks).
local function setLang(lang)
  for k, v in pairs(STRINGS.en) do L[k] = v end
  for k, v in pairs(STRINGS[lang] or {}) do L[k] = v end
end
setLang("en")

return { STRINGS = STRINGS, L = L, setLang = setLang }

end
