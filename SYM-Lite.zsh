#!/bin/zsh --no-rcs
# shellcheck shell=bash

####################################################################################################
#
# SYM-Lite
#
# - Lean, purpose-built script for executing approved software and management actions
# - User selects which items to install/execute via swiftDialog selection UI
# - Monitors execution progress via swiftDialog Inspect Mode
# - No user input prompts beyond selection (no asset tag, computer name, etc.)
#
# https://snelson.us/sym
#
####################################################################################################
#
# HISTORY
#
# Version 2.0.0b4, 03-Dec-2026, Dan K. Snelson (@dan-snelson)
# - A fresh Mac (no Homebrew) now needs one run instead of two: Homebrew casks and formulae are no longer hidden when `brew` is missing; they're listed (interactive) or accepted (silent) and run after the Installomator `homebrew` label installs Homebrew
# - When Homebrew items are selected, the Installomator `homebrew` label moves to the front of the run (interactive mode sorts by display name; silent mode keeps CSV order); when Homebrew is missing and the label isn't selected (or isn't in the Parameter 5 allowlist), SYM-Lite adds it
# - When Homebrew items are selected, Jamf policy items run after them (keeping their relative order), so a policy that checks the user's login shell sees Homebrew's tools
# - Homebrew items are still hidden when the Installomator `homebrew` label is unavailable for the run, or when `brewPath` is set but not executable
# - When Homebrew is missing, the selection dialog says Homebrew casks and formulae install after Homebrew, which is added automatically
# - On Apple silicon, after the last Homebrew item (and before the first Jamf policy item), SYM-Lite appends `eval "$(/opt/homebrew/bin/brew shellenv)"` to the logged-in user's `~/.zprofile` (written as that user, never `root`) unless it's already there, so `/opt/homebrew/bin` precedes `/usr/bin` and `python3` is Homebrew's; non-zsh login shells log a `[WARNING]` with the line to add; disable with `homebrewAddShellEnvironmentToZprofile="false"`
# - After the last Homebrew item, SYM-Lite logs which `python3` the user's login shell resolves; when Homebrew `python3` is expected, a `[WARNING]` flags `/usr/bin/python3`, a missing `python3`, or a version older than 3.10 (`/usr/bin/python3` is never executed, because its stub prompts for Command Line Tools)
# - Added Homebrew formulae: Colima (`colima`), Docker CLI (`docker`), Docker Compose (`docker-compose`), Docker Credential Helper (`docker-credential-helper`), GitHub CLI (`gh`), GNU Coreutils (`coreutils`), JFrog CLI (`jfrog-cli`), Python 3 (`python3`), tfenv (Terraform) (`tfenv`)
# - **Breaking:** selection and completion dialog height (`dialogHeight`) moved from Parameter 6 to Parameter 8; update Jamf policies that set Parameter 6 to a height (otherwise the number becomes the selection dialog title and the height falls back to `675`)
# - Parameter 6 sets the selection dialog title (default: `Setup Your Mac Lite: Developer Edition`); it also titles the "No selectable items" dialog
# - Parameter 7 replaces the selection dialog's built-in greeting, verbatim (swiftDialog renders `\n` and Markdown); "Select at least one item" is still appended; silent mode ignores Parameters 6 and 7
# - Homebrew cask command-line binaries (e.g., `claude`, `codex`, `op`): after install, SYM-Lite removes `com.apple.quarantine` from the real file (symlinks resolved) as the logged-in user, only when it's a Mach-O signed with Developer ID Application and hardened runtime; otherwise it logs a `[WARNING]` and keeps the flag; this prevents a hidden Gatekeeper prompt (a ~5-minute block, then kill) when a later Jamf policy runs the binary and the online notarization check fails (e.g., behind a TLS-inspecting proxy); disable with `homebrewAutoRemoveQuarantineCLI="false"`; `.app` handling (`homebrewAutoRemoveQuarantine`) is unchanged
# - Homebrew commands set `HOMEBREW_NO_INSTALL_CLEANUP=1`, so an install no longer prunes other formulae or the user's caches
# - swiftDialog Inspect Mode output no longer leaks unprefixed `[SWIFTDIALOG]` lines into the Jamf policy log
# - "Dialog did not close … requesting quit" now logs as `[INFO]` (was `[WARNING]`); Total Elapsed Time is logged once (was twice)
#
####################################################################################################



####################################################################################################
#
# Global Variables
#
####################################################################################################

export PATH=/usr/bin:/bin:/usr/sbin:/sbin
setopt NONOMATCH
setopt TYPESET_SILENT

# Script Version
scriptVersion="2.0.0b4"

# Script Human-readable Name
humanReadableScriptName="Setup Your Mac Lite: Developer Edition"

# Organization's Script Name
organizationScriptName="SYML"

# Client-side Log
scriptLog="/var/log/org.churchofjesuschrist.log"

# Installomator Log
installomatorLog="/var/log/Installomator.log"

# Elapsed Time
SECONDS="0"

# Minimum Required Version of swiftDialog
swiftDialogMinimumRequiredVersion="3.1.0.4994"

# Load is-at-least for version comparison
autoload -Uz is-at-least



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Runtime Parameters
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Runtime inputs (Jamf parameters by default; CLI flags can override)
operationMode="${4:-"interactive"}"                             # Parameter 4: Operation Mode [ interactive (default) | silent ]
operationMode="${operationMode:l}"
operationsCSV="${5:-""}"                                        # Parameter 5: Comma-separated list of item IDs (silent: items to run; interactive: optional selection dialog allowlist)
selectionDialogTitle="${6:-"${humanReadableScriptName}"}"       # Parameter 6: Selection dialog title (default: humanReadableScriptName)
selectionDialogMessage="${7:-""}"                               # Parameter 7: Selection dialog message (default: built-in greeting)
dialogHeight="${8:-"675"}"                                      # Parameter 8: Selection and completion dialog height, in pixels (default: 675)



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Organization Variables
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Organization's swiftDialog Inspect Mode Preset Option (See: https://swiftdialog.app/advanced/inspect-mode/)
organizationPreset="2"

# Organization's Installomator Path
organizationInstallomatorFile="/Library/Application Support/AppAutoPatch/Installomator/Installomator.sh"

# Organization's Jamf Binary Path
jamfBinary="/usr/local/jamf/bin/jamf"

# Optional Homebrew binary override (otherwise /opt/homebrew/bin/brew, then /usr/local/bin/brew)
brewPath=""

# Enable or disable Jamf policy items
enableJamfPolicyItems="true"

# Enable or disable Homebrew package items
enableHomebrewItems="true"

# Update Homebrew metadata once before the first Homebrew package install
homebrewUpdateBeforeInstall="false"

# Create zsh and fish completion directories under the brew prefix (as the Homebrew user) before the first Homebrew install
homebrewCreateCompletionDirectories="true"

# Install Apple's Command Line Tools (as root, via softwareupdate) when git is missing, so Homebrew isn't degraded
homebrewAutoInstallCommandLineTools="true"

# Trust configured third-party tap items (`user/tap/name`) before install; official taps are always trusted
homebrewAutoTrustItems="true"

# Remove Apple's quarantine flag from installed Homebrew cask apps (only when Gatekeeper accepts the app)
homebrewAutoRemoveQuarantine="false"

# Remove Apple's quarantine flag from installed Homebrew cask command-line binaries (only when signed with Developer ID and hardened runtime)
homebrewAutoRemoveQuarantineCLI="true"

# Add `brew shellenv` to the logged-in user's ~/.zprofile (Apple silicon only) so Homebrew precedes /usr/bin
homebrewAddShellEnvironmentToZprofile="true"

# Organization's Overlayicon URL
organizationOverlayiconURL="https://swiftdialog.app/_astro/dialog_logo.CZF0LABZ_ZjWz8w.webp"

# Main Dialog Icon
mainDialogIcon="https://raw.githubusercontent.com/setup-your-mac/Setup-Your-Mac/refs/heads/main/images/SYM_icon.png"

# Dialog presentation defaults
fontSize="14"
selectionDialogDefaultChecked="true"
selectionDialogStatusSublabelsEnabled="true"

# Restart prompt behavior
restartPromptEnabled="true"



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Item Configuration Arrays
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Homebrew prefix for validation paths (`hw.optional.arm64` reads 1 on Apple silicon, even under Rosetta)
if [[ "$( /usr/sbin/sysctl -in hw.optional.arm64 )" == "1" ]]; then
    homebrewPrefix="/opt/homebrew"
else
    homebrewPrefix="/usr/local"
fi

# Installomator Labels
# Format: "label | Display Name | Validation Path | Icon URL"
installomatorLabels=(
    "androidstudio | Android Studio | /Applications/Android Studio.app | https://use2.ics.services.jamfcloud.com/icon/hash_f7021d808263d18f52ba2535ec66d35f8bb24b08ab9bff6aee22ecb319159904"
    "awsvpnclient | AWS VPN Client | /Applications/AWS VPN Client/AWS VPN Client.app | https://usw2.ics.services.jamfcloud.com/icon/hash_1d1bef5523d9f7eca5a45f2db9a63732e85edb5f914220807ca740ba7c4881b9"
    "bruno | Bruno | /Applications/Bruno.app | https://usw2.ics.services.jamfcloud.com/icon/hash_48501630ad2f5dd5de3e055d6acdda07682895440cad366ee7befac71cab1399"
    "charles | Charles Proxy | /Applications/Charles.app | https://use2.ics.services.jamfcloud.com/icon/hash_59b395ca81889a6d83deda8e6babc5ae4bc5931d36a72b738fe30b84d027593d"
    "claudedesktop | Claude Desktop | /Applications/Claude.app | https://appinstallers-packages.services.jamfcloud.com/icons/6DC.png"
    "docker | Docker | /Applications/Docker.app | https://usw2.ics.services.jamfcloud.com/icon/hash_a344dca5fdc0e86822e8f21ec91088e6591b1e292bdcebdee1281fbd794c2724"
    "firefoxesr | Firefox ESR | /Applications/Firefox.app | https://appinstallers-packages.services.jamfcloud.com/icons/0B3.png"
    "homebrew | Homebrew | ${homebrewPrefix}/bin/brew | https://usw2.ics.services.jamfcloud.com/icon/hash_9edff3eb98482a1aaf17f8560488f7b500cc7dc64955b8a9027b3801cab0fd82"
    "jetbrainsintellijidea | IntelliJ IDEA | /Applications/IntelliJ IDEA.app | https://usw2.ics.services.jamfcloud.com/icon/hash_f669d73acc06297e1fc2f65245cfbdace03263f81aebf95444a8360a101b239d"
    "nova | Nova | /Applications/Nova.app | https://use1.ics.services.jamfcloud.com/icon/hash_2386d11c960c252a4db75f49b5e82e5ba7adc1394a446e6ce11a91227d842c37"
    "codex | OpenAI ChatGPT Codex | /Applications/ChatGPT.app | https://usw2.ics.services.jamfcloud.com/icon/hash_be9d2917e81980484f875d9056e5e4aa45d59dffa7b03c20f8dbb5137e96ee26"
    "mysqlworkbenchce | Oracle MySQL Workbench CE | /Applications/MySQL Workbench CE.app | https://use1.ics.services.jamfcloud.com/icon/hash_71e24673da893103d14bd22e445a8754120b3795d8dd6a811564b809a169f0c6"
    "otter | Otter AI | /Applications/Otter.app | https://use1.ics.services.jamfcloud.com/icon/hash_c53dfc2bc61084eec32f9825e57f836b181c2d9fb85ba5a9693ab11bc6f9ec31"
    "outsystemsservicestudio | OutSystems Service Studio | /Applications/ServiceStudio.app | https://use1.ics.services.jamfcloud.com/icon/hash_4747cc71bdb457ec09db67492b2db22943939cd4257f143478413df5ba21b3a8"
    "pique | Pique | /Applications/Pique.app | https://usw2.ics.services.jamfcloud.com/icon/hash_7d2539860cca6ec5ea5a71cba2aee7d93b9534e4267c16f73c7035f3dc025b9c"
    "visualstudiocode | Visual Studio Code | /Applications/Visual Studio Code.app | https://appinstallers-packages.services.jamfcloud.com/icons/0AF.png"
)

configuredInstallomatorLabels=("${installomatorLabels[@]}")

# Jamf Pro Policies
# Format: "trigger | Display Name | Validation Path | Icon URL"
jamfPolicyItems=(
    "appleXcode | Xcode | /Applications/Xcode.app | https://usw2.ics.services.jamfcloud.com/icon/hash_583afb5af440479d642b3c35ec4ec3ad06c74ec814dba9af84e4e69202edf62a"
)

configuredJamfPolicyItems=("${jamfPolicyItems[@]}")

# Homebrew Items
# Format: "cask:token | Display Name | Validation Path | Icon URL"
homebrewItems=(
    "cask:1password-cli | 1Password CLI | ${homebrewPrefix}/bin/op | https://usw2.ics.services.jamfcloud.com/icon/hash_9456dcae0b68fa522a7b411e7ebd2f9062a1a60cb0681ab3cbad3dda64a410c6"
    "cask:claude-code | Claude CLI | ${homebrewPrefix}/bin/claude | https://appinstallers-packages.services.jamfcloud.com/icons/6DC.png"
    "cask:codex | codex-cli | ${homebrewPrefix}/bin/codex | https://usw2.ics.services.jamfcloud.com/icon/hash_9d2a1b6f204d2a0d6e99dfc7a411edc0d269c1ab748514dcdde46ea7b4277e51"
    "formula:colima | Colima | ${homebrewPrefix}/bin/colima | https://usw2.ics.services.jamfcloud.com/icon/hash_a9a7557b3142dd165372a1e66bca2533c783723956f1415861eac6fd5058b588"
    "formula:direnv | direnv | ${homebrewPrefix}/bin/direnv | https://usw2.ics.services.jamfcloud.com/icon/hash_a9a7557b3142dd165372a1e66bca2533c783723956f1415861eac6fd5058b588"
    "formula:docker | Docker CLI | ${homebrewPrefix}/bin/docker | https://usw2.ics.services.jamfcloud.com/icon/hash_a344dca5fdc0e86822e8f21ec91088e6591b1e292bdcebdee1281fbd794c2724"
    "formula:docker-compose | Docker Compose | ${homebrewPrefix}/bin/docker-compose | https://usw2.ics.services.jamfcloud.com/icon/hash_a344dca5fdc0e86822e8f21ec91088e6591b1e292bdcebdee1281fbd794c2724"
    "formula:docker-credential-helper | Docker Credential Helper | ${homebrewPrefix}/bin/docker-credential-osxkeychain | https://usw2.ics.services.jamfcloud.com/icon/hash_a344dca5fdc0e86822e8f21ec91088e6591b1e292bdcebdee1281fbd794c2724"
    "formula:gh | GitHub CLI | ${homebrewPrefix}/bin/gh | https://appinstallers-packages.services.jamfcloud.com/icons/0C8.png"
    "formula:coreutils | GNU Coreutils | ${homebrewPrefix}/bin/gtimeout | https://usw2.ics.services.jamfcloud.com/icon/hash_a9a7557b3142dd165372a1e66bca2533c783723956f1415861eac6fd5058b588"
    "formula:jfrog-cli | JFrog CLI | ${homebrewPrefix}/bin/jf | https://usw2.ics.services.jamfcloud.com/icon/hash_f4ad183b00506d019c9529568c67f5fbde9656c9fbf5d9814139db8c40fe7acc"
    "cask:mem | Mem AI | /Applications/Mem.app | https://use1.ics.services.jamfcloud.com/icon/hash_62e0fba2609b56b27ddaafa0c4add4d0b2ce372094ad12f6b8a05f2bfe2cc236"
    "formula:python3 | Python 3 | ${homebrewPrefix}/bin/python3 | https://usw2.ics.services.jamfcloud.com/icon/hash_8d443619ff847ed683948b64df147ea802d6844fbd691beb202cc48dd421afe3"
    "cask:soulver | Soulver AI | /Applications/Soulver 3.app | https://use1.ics.services.jamfcloud.com/icon/hash_d6c332f220193ed32f94839dde785921185b4ecc4de6687b5ef9d7a0add42dca"
    "formula:tfenv | Terraform | ${homebrewPrefix}/bin/tfenv | https://usw2.ics.services.jamfcloud.com/icon/hash_c5c0d2d205848e646e0c8d6bdac18ceee65f4461438185a972f86286332fd226"
    "cask:wpsoffice | WPS Office | /Applications/wpsoffice.app | https://use1.ics.services.jamfcloud.com/icon/hash_ed541f6a4ce8422f9230153519391cb9095744d2e459e1baa3453df4dab5db5b"
)

configuredHomebrewItems=("${homebrewItems[@]}")


# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# swiftDialog Variables
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# swiftDialog App Bundle
dialogAppBundle="/Library/Application Support/Dialog/Dialog.app"

# swiftDialog Binary Path (root-owned app bundle path; avoids /usr/local/bin, which may be user-owned on Intel Homebrew Macs)
dialogBinary="${dialogAppBundle}/Contents/MacOS/dialogcli"

# swiftDialog Runtime Directory (root-owned, 755; holds user hand-off files so they can't be swapped)
dialogRuntimeDirectory=""

# swiftDialog Inspect Mode JSON File
dialogInspectModeJSONFile=""

# swiftDialog Command File
dialogCommandFile=""



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Runtime Tracking Variables
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

selectedItems=()
selectedInstallomatorLabels=()
selectedJamfPolicies=()
selectedHomebrewItems=()
failedItems=()
completedItems=()
skippedItems=()
completionReportRecords=()
completionDialogJSONFile=""
dialogPID=""
dialogTemporaryDirectory=""
selectionDialogOptionRecords=()
selectionDialogAllowedItemIDs=()
selectionDialogTotalItemCount=0
selectionDialogDisabledItemCount=0
selectionDialogCheckboxesJSON=""
effectiveBrewPath=""
homebrewUpdateAttempted="false"
homebrewUpdateSucceeded="false"
homebrewCompletionDirectoriesAttempted="false"
homebrewGitPath=""
commandLineToolsAttempted="false"
commandLineToolsTriggerFile="/tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress"
commandLineToolsTriggerFileCreated="false"
commandLineToolsInspectMarkerFile=""
homebrewVersionLogged="false"
homebrewCommandEnvironment=()
loggedInUserIsAdmin=""
homebrewExecutionUser=""
homebrewItemsDeferred="false"



####################################################################################################
#
# Logging Helpers
#
####################################################################################################

function updateScriptLog() {
    local level="$1"
    local message="$2"
    echo "${organizationScriptName} (${scriptVersion}): $(date '+%Y-%m-%d %H:%M:%S')  [${level}] ${message}" | tee -a "${scriptLog}" >&2
}

function preFlight()    { updateScriptLog "PRE-FLIGHT" "${1}"; }
function logComment()   { updateScriptLog "INFO" "${1}"; }
function notice()       { updateScriptLog "NOTICE" "${1}"; }
function info()         { updateScriptLog "INFO" "${1}"; }
function warning()      { updateScriptLog "WARNING" "${1}"; }
function errorOut()     { updateScriptLog "ERROR" "${1}"; }
function fatal()        { updateScriptLog "FATAL ERROR" "${1}"; exit 10; }

function cleanup() {
    if [[ -n "${dialogInspectModeJSONFile}" && -e "${dialogInspectModeJSONFile}" ]]; then
        rm -f -- "${dialogInspectModeJSONFile}" 2>/dev/null
        dialogInspectModeJSONFile=""
    fi

    removeDialogCommandFile

    # Remove the Command Line Tools trigger file only if SYM-Lite created it
    if [[ "${commandLineToolsTriggerFileCreated}" == "true" ]]; then
        rm -f -- "${commandLineToolsTriggerFile}" 2>/dev/null
        commandLineToolsTriggerFileCreated="false"
    fi

    if [[ -n "${completionDialogJSONFile}" && -e "${completionDialogJSONFile}" ]]; then
        rm -f -- "${completionDialogJSONFile}" 2>/dev/null
        completionDialogJSONFile=""
    fi

    if [[ -n "${dialogTemporaryDirectory}" && -d "${dialogTemporaryDirectory}" ]]; then
        case "${dialogTemporaryDirectory}" in
            /tmp/*|/var/tmp/*|/private/tmp/*)
                rm -rf -- "${dialogTemporaryDirectory}" 2>/dev/null
                ;;
        esac
    fi

    if [[ -n "${dialogRuntimeDirectory}" && -d "${dialogRuntimeDirectory}" ]]; then
        case "${dialogRuntimeDirectory}" in
            /tmp/*|/var/tmp/*|/private/tmp/*)
                rm -rf -- "${dialogRuntimeDirectory}" 2>/dev/null
                dialogRuntimeDirectory=""
                ;;
        esac
    fi
}
trap cleanup EXIT



####################################################################################################
#
# Core Helper Functions
#
####################################################################################################

function currentLoggedInUser() {
    local shouldLog="${1:-true}"

    loggedInUser=$( /bin/echo "show State:/Users/ConsoleUser" | /usr/sbin/scutil | /usr/bin/awk '/Name :/ { print $3 }' )

    if [[ "${shouldLog}" == "true" ]]; then
        preFlight "Current Logged-in User: ${loggedInUser}"
    fi
}

function updateLoggedInUserDetails() {
    loggedInUserFullname=$( /usr/bin/id -F "${loggedInUser}" )
    loggedInUserFirstname=$( /bin/echo "${loggedInUserFullname}" | /usr/bin/sed -E 's/^.*, // ; s/([^ ]*).*/\1/' | /usr/bin/sed 's/\(.\{25\}\).*/\1…/' | /usr/bin/awk '{print ( $0 == toupper($0) ? toupper(substr($0,1,1))substr(tolower($0),2) : toupper(substr($0,1,1))substr($0,2) )}' )
    loggedInUserID=$( /usr/bin/id -u "${loggedInUser}" )
    loggedInUserHomeDirectory=$( /usr/bin/dscl -plist . read "/Users/${loggedInUser}" NFSHomeDirectory 2>/dev/null | /usr/bin/plutil -extract "dsAttrTypeStandard:NFSHomeDirectory.0" raw -o - - 2>/dev/null )
}

function isSystemConsoleUser() {
    case "$1" in
        ""|loginwindow|_mbsetupuser|root ) return 0 ;;
        * ) return 1 ;;
    esac
}

function requireLoggedInUser() {
    local context="${1:-perform a UI action}"

    currentLoggedInUser "false"

    if isSystemConsoleUser "${loggedInUser}"; then
        fatal "No valid logged-in GUI user detected; cannot ${context}."
    fi

    if ! /usr/bin/id -u "${loggedInUser}" >/dev/null 2>&1; then
        fatal "Logged-in GUI user '${loggedInUser}' is not resolvable; cannot ${context}."
    fi

    updateLoggedInUserDetails
}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Run command as logged-in user (thanks, @scriptingosx!)
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function runAsUser() {
    local user="$1"
    shift
    local userID=""

    if [[ -z "${user}" ]]; then
        "$@"
        return $?
    fi

    userID="$(id -u "${user}" 2>/dev/null)"
    if [[ "${userID}" =~ ^[0-9]+$ ]]; then
        /bin/launchctl asuser "${userID}" /usr/bin/sudo -u "${user}" "$@"
        return $?
    fi

    /usr/bin/sudo -u "${user}" "$@"
}

# Output is discarded: swiftDialog's `[SWIFTDIALOG] readiness_file:` / `published_session:` stdout lines
# leaked unprefixed into the Jamf policy log; the only caller (Inspect Mode launch) never reads stdout
function launchAsUserInBackground() {
    local user="$1"
    shift
    local userID=""

    if [[ -z "${user}" ]]; then
        "$@" >/dev/null 2>&1 &
        dialogPID=$!
        return 0
    fi

    userID="$(id -u "${user}" 2>/dev/null)"
    if [[ ! "${userID}" =~ ^[0-9]+$ ]]; then
        errorOut "Unable to resolve user ID for '${user}' while launching background process"
        return 1
    fi

    /bin/launchctl asuser "${userID}" /usr/bin/sudo -u "${user}" "$@" >/dev/null 2>&1 &
    dialogPID=$!
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Parse Installomator Item Configuration
# Input: "label | displayName | validationPath | iconURL"
# Output: Sets global variables itemLabel, itemDisplayName, itemValidationPath, itemIconURL
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function parseInstallomatorItem() {
    local itemConfig="$1"
    local parts=("${(@s: | :)itemConfig}")

    itemLabel="${parts[1]}"
    itemDisplayName="${parts[2]}"
    itemValidationPath="${parts[3]}"
    itemIconURL="${parts[4]}"
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Parse Jamf Policy Item Configuration
# Input: "trigger | displayName | validationPath | iconURL"
# Output: Sets global variables itemTrigger, itemDisplayName, itemValidationPath, itemIconURL
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function parseJamfPolicyItem() {
    local itemConfig="$1"
    local parts=("${(@s: | :)itemConfig}")

    itemTrigger="${parts[1]}"
    itemDisplayName="${parts[2]}"
    itemValidationPath="${parts[3]}"
    itemIconURL="${parts[4]}"
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Parse Homebrew Item Configuration
# Input: "cask:token | displayName | validationPath | iconURL"
# Output: Sets global variables itemHomebrewID, itemBrewMode, itemBrewToken, itemDisplayName, itemValidationPath, itemIconURL
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function parseHomebrewItem() {
    local itemConfig="$1"
    local parts=("${(@s: | :)itemConfig}")

    itemHomebrewID="${parts[1]}"
    itemBrewMode="${itemHomebrewID%%:*}"
    itemBrewToken="${itemHomebrewID#*:}"
    itemDisplayName="${parts[2]}"
    itemValidationPath="$(resolveHomebrewValidationPath "${parts[3]}")"
    itemIconURL="${parts[4]}"
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Resolve Homebrew Validation Path
# Input: Configured validation path
# Output: Effective validation path on stdout; `/Applications/…` paths also match `~/Applications/…`,
#         which is where casks install for non-admin users
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function resolveHomebrewValidationPath() {
    local validationPath="$1"
    local userValidationPath=""

    if [[ "${validationPath}" != /Applications/* || -z "${loggedInUserHomeDirectory}" ]]; then
        print -r -- "${validationPath}"
        return 0
    fi

    userValidationPath="${loggedInUserHomeDirectory}${validationPath}"

    if [[ -e "${validationPath}" ]]; then
        print -r -- "${validationPath}"
    elif [[ -e "${userValidationPath}" || "${loggedInUserIsAdmin}" == "false" ]]; then
        print -r -- "${userValidationPath}"
    else
        print -r -- "${validationPath}"
    fi
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Get Selection Dialog Status Text
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function getSelectionDialogStatusText() {
    local validationPath="$1"

    if isValidationPathPresent "${validationPath}"; then
        print -r -- "Already installed"
    else
        print -r -- "New installation"
    fi
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Get Selection Dialog Label
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function getSelectionDialogLabel() {
    local displayName="$1"
    local validationPath="$2"
    local itemStatusText=""

    if [[ "${selectionDialogStatusSublabelsEnabled:l}" == "true" ]]; then
        itemStatusText=$(getSelectionDialogStatusText "${validationPath}")
        print -r -- "${displayName}"$'\n'"${itemStatusText}"
    else
        print -r -- "${displayName}"
    fi
}

function getSelectionDialogCheckboxesJSON() {
    local -a allSortKeys=()
    local -a usedCheckboxLabels=()
    local item=""
    local entry=""
    local checkboxItemsJSON=""
    local separator=""
    local checkboxLabel=""
    local escapedCheckboxLabel=""
    local escapedIconURL=""
    local checkboxChecked="false"
    local checkboxDisabled="false"
    local itemID=""
    local existingLabel=""
    local escapedItemID=""
    local -A allowedItemIDMap=()

    selectionDialogOptionRecords=()
    selectionDialogTotalItemCount=0
    selectionDialogDisabledItemCount=0

    # Optional allowlist from operationsCSV (interactive mode); empty shows all items
    for itemID in "${selectionDialogAllowedItemIDs[@]}"; do
        allowedItemIDMap[${itemID}]=1
    done

    for item in "${installomatorLabels[@]}"; do
        local parts=("${(@s: | :)item}")
        [[ ${#allowedItemIDMap} -gt 0 && -z "${allowedItemIDMap[${parts[1]}]}" ]] && continue
        allSortKeys+=("${parts[2]} | installomator | ${item}")
    done
    for item in "${jamfPolicyItems[@]}"; do
        local parts=("${(@s: | :)item}")
        [[ ${#allowedItemIDMap} -gt 0 && -z "${allowedItemIDMap[${parts[1]}]}" ]] && continue
        allSortKeys+=("${parts[2]} | jamf | ${item}")
    done
    for item in "${homebrewItems[@]}"; do
        local parts=("${(@s: | :)item}")
        [[ ${#allowedItemIDMap} -gt 0 && -z "${allowedItemIDMap[${parts[1]}]}" ]] && continue
        allSortKeys+=("${parts[2]} | homebrew | ${item}")
    done

    for entry in "${(oi)allSortKeys[@]}"; do
        ((selectionDialogTotalItemCount++))
        local entryParts=("${(@s: | :)entry}")
        local itemType="${entryParts[2]}"
        local itemConfig="${(j: | :)entryParts[3,-1]}"

        if [[ "${itemType}" == "installomator" ]]; then
            parseInstallomatorItem "${itemConfig}"
            itemID="${itemLabel}"
        elif [[ "${itemType}" == "jamf" ]]; then
            parseJamfPolicyItem "${itemConfig}"
            itemID="${itemTrigger}"
        else
            parseHomebrewItem "${itemConfig}"
            itemID="${itemHomebrewID}"
        fi

        checkboxLabel=$(getSelectionDialogLabel "${itemDisplayName}" "${itemValidationPath}")
        for existingLabel in "${usedCheckboxLabels[@]}"; do
            if [[ "${existingLabel}" == "${checkboxLabel}" ]]; then
                checkboxLabel="${checkboxLabel} (${itemID})"
                break
            fi
        done
        usedCheckboxLabels+=("${checkboxLabel}")

        if [[ "${selectionDialogStatusSublabelsEnabled:l}" == "true" ]] && isValidationPathPresent "${itemValidationPath}"; then
            checkboxDisabled="true"
            ((selectionDialogDisabledItemCount++))
        else
            checkboxDisabled="false"
            selectionDialogOptionRecords+=("${itemID}")
        fi

        if [[ "${selectionDialogDefaultChecked:l}" == "true" ]] && [[ "${checkboxDisabled}" == "false" ]]; then
            checkboxChecked="true"
        else
            checkboxChecked="false"
        fi

        escapedCheckboxLabel=$(escapeJSONString "${checkboxLabel}")
        escapedItemID=$(escapeJSONString "${itemID}")
        escapedIconURL=$(escapeJSONString "${itemIconURL}")
        checkboxItemsJSON="${checkboxItemsJSON}${separator}{\"label\":\"${escapedCheckboxLabel}\",\"name\":\"${escapedItemID}\",\"checked\":${checkboxChecked},\"disabled\":${checkboxDisabled},\"icon\":\"${escapedIconURL}\"}"
        separator=","
    done

    selectionDialogCheckboxesJSON="[${checkboxItemsJSON}]"
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Get Available Installomator Labels
# Parses the active Installomator file for top-level case arms under `case $label in`
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function getAvailableInstallomatorLabels() {
    local -a availableLabels=()
    local -A availableLabelMap=()
    local labelArmsOutput=""
    local labelArm=""
    local labelAlias=""

    if ! labelArmsOutput=$(/usr/bin/awk '
        BEGIN {
            inLabelCase = 0
            caseDepth = 0
            continuedArm = ""
        }

        /^[[:space:]]*case[[:space:]]+\$label[[:space:]]+in[[:space:]]*$/ {
            inLabelCase = 1
            caseDepth = 1
            next
        }

        inLabelCase {
            if (continuedArm != "") {
                if (caseDepth != 1) {
                    exit 2
                }

                if ($0 ~ /^[[:space:]]*[A-Za-z0-9_*][A-Za-z0-9_|-]*\|\\[[:space:]]*$/) {
                    labelFragment = $0
                    sub(/^[[:space:]]*/, "", labelFragment)
                    sub(/\\[[:space:]]*$/, "", labelFragment)
                    continuedArm = continuedArm labelFragment
                    next
                }

                if ($0 ~ /^[[:space:]]*[A-Za-z0-9_*][A-Za-z0-9_|-]*\)[[:space:]]*$/) {
                    labelFragment = $0
                    sub(/^[[:space:]]*/, "", labelFragment)
                    sub(/\)[[:space:]]*$/, "", labelFragment)
                    print continuedArm labelFragment
                    continuedArm = ""
                    next
                }

                exit 2
            }

            if ($0 ~ /^[[:space:]]*case[[:space:]].*[[:space:]]+in[[:space:]]*$/) {
                caseDepth++
                next
            }

            if ($0 ~ /^[[:space:]]*esac([[:space:]]*;.*)?[[:space:]]*$/) {
                caseDepth--
                if (caseDepth == 0) {
                    exit
                }
                next
            }

            if (caseDepth == 1 && $0 ~ /^[[:space:]]*[A-Za-z0-9_*][A-Za-z0-9_|-]*\|\\[[:space:]]*$/) {
                continuedArm = $0
                sub(/^[[:space:]]*/, "", continuedArm)
                sub(/\\[[:space:]]*$/, "", continuedArm)
                next
            }

            if (caseDepth == 1 && $0 ~ /^[[:space:]]*[A-Za-z0-9_*][A-Za-z0-9_|-]*\)[[:space:]]*$/) {
                labelArm = $0
                sub(/^[[:space:]]*/, "", labelArm)
                sub(/\)[[:space:]]*$/, "", labelArm)
                print labelArm
            }
        }

        END {
            if (continuedArm != "") {
                exit 2
            }
        }
    ' "${organizationInstallomatorFile}"); then
        return 1
    fi

    while IFS= read -r labelArm; do
        [[ -z "${labelArm}" ]] && continue

        for labelAlias in "${(@s:|:)labelArm}"; do
            labelAlias="${labelAlias// /}"

            case "${labelAlias}" in
                longversion|valuesfromarguments|'*')
                    continue
                    ;;
            esac

            if (( ! ${+availableLabelMap[$labelAlias]} )); then
                availableLabelMap[$labelAlias]=1
                availableLabels+=("${labelAlias}")
            fi
        done
    done <<< "${labelArmsOutput}"

    print -l -- "${availableLabels[@]}"
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Validate Installomator Ownership (executed as root, so require an absolute, non-symlinked path that is
# root-owned with no group / other write bit at every level up to `/`)
# Sets: installomatorCheckPath, installomatorOwner, installomatorMode (describe the first failing level)
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function validateInstallomatorOwnership() {
    installomatorCheckPath="${organizationInstallomatorFile}"
    installomatorOwner=""
    installomatorMode=""

    if [[ "${installomatorCheckPath}" != /* ]]; then
        installomatorOwner="relative path"
        return 1
    fi

    if [[ -L "${installomatorCheckPath}" ]]; then
        installomatorOwner="symlink"
        return 1
    fi

    while true; do
        installomatorOwner=$( /usr/bin/stat -f '%Su' "${installomatorCheckPath}" 2>/dev/null )
        installomatorMode=$( /usr/bin/stat -f '%Lp' "${installomatorCheckPath}" 2>/dev/null )

        if [[ "${installomatorOwner}" != "root" || -z "${installomatorMode}" ]] || (( 8#${installomatorMode} & 8#022 )); then
            return 1
        fi

        [[ "${installomatorCheckPath}" == "/" ]] && break
        installomatorCheckPath="${installomatorCheckPath:h}"
    done

    return 0
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Normalize Installomator Label Availability
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function normalizeInstallomatorLabels() {
    local configuredLabelCount="${#configuredInstallomatorLabels[@]}"
    local -a normalizedInstallomatorLabels=()
    local -a availableInstallomatorLabels=()
    local -A availableInstallomatorLabelMap=()
    local availableLabelsOutput=""
    local item=""
    local label=""
    local displayName=""
    local filteredLabelCount=0
    local availableLabel=""

    if [[ ${configuredLabelCount} -eq 0 ]]; then
        installomatorLabels=()
        preFlight "No Installomator labels configured"
        return 0
    fi

    if [[ ! -e "${organizationInstallomatorFile}" ]]; then
        installomatorLabels=()
        warning "Installomator not found at ${organizationInstallomatorFile}; hiding Installomator labels for this run"
        return 0
    elif [[ ! -f "${organizationInstallomatorFile}" ]]; then
        installomatorLabels=()
        warning "Installomator is not a regular file at ${organizationInstallomatorFile}; hiding Installomator labels for this run"
        return 0
    elif [[ ! -r "${organizationInstallomatorFile}" ]]; then
        installomatorLabels=()
        warning "Installomator is not readable at ${organizationInstallomatorFile}; hiding Installomator labels for this run"
        return 0
    elif [[ ! -x "${organizationInstallomatorFile}" ]]; then
        installomatorLabels=()
        warning "Installomator is not executable at ${organizationInstallomatorFile}; hiding Installomator labels for this run"
        return 0
    elif [[ ! -s "${organizationInstallomatorFile}" ]]; then
        installomatorLabels=()
        warning "Installomator at ${organizationInstallomatorFile} is zero bytes; hiding Installomator labels for this run"
        return 0
    fi

    local installomatorCheckPath=""
    local installomatorOwner=""
    local installomatorMode=""
    if ! validateInstallomatorOwnership; then
        installomatorLabels=()
        warning "Installomator path ${installomatorCheckPath} is not root-owned, is group / other writable, or is a symlink (${installomatorOwner}:${installomatorMode}); hiding Installomator labels for this run"
        return 0
    fi

    preFlight "Installomator found at ${organizationInstallomatorFile}; validating configured labels"

    if ! availableLabelsOutput="$(getAvailableInstallomatorLabels)"; then
        installomatorLabels=()
        warning "Failed to parse Installomator labels from ${organizationInstallomatorFile}; hiding Installomator labels for this run"
        return 0
    fi

    availableInstallomatorLabels=("${(@f)availableLabelsOutput}")

    if [[ ${#availableInstallomatorLabels[@]} -eq 0 ]]; then
        installomatorLabels=()
        warning "No Installomator labels were parsed from ${organizationInstallomatorFile}; hiding Installomator labels for this run"
        return 0
    fi

    for availableLabel in "${availableInstallomatorLabels[@]}"; do
        availableInstallomatorLabelMap[$availableLabel]=1
    done

    for item in "${configuredInstallomatorLabels[@]}"; do
        parseInstallomatorItem "${item}"
        label="${itemLabel}"
        displayName="${itemDisplayName}"

        if (( ${+availableInstallomatorLabelMap[$label]} )); then
            normalizedInstallomatorLabels+=("${item}")
        else
            errorOut "Configured Installomator label '${label}' (${displayName}) is not available in ${organizationInstallomatorFile}; hiding it from this run"
            ((filteredLabelCount++))
        fi
    done

    installomatorLabels=("${normalizedInstallomatorLabels[@]}")
    preFlight "Installomator label validation complete: ${#installomatorLabels[@]} available, ${filteredLabelCount} filtered"
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Normalize Jamf Policy Item Availability
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function normalizeJamfPolicyItems() {
    local jamfPolicyItemsSetting="${enableJamfPolicyItems:l}"

    if [[ "${jamfPolicyItemsSetting}" != "true" && "${jamfPolicyItemsSetting}" != "false" ]]; then
        warning "Invalid enableJamfPolicyItems value '${enableJamfPolicyItems}'; defaulting to true"
        enableJamfPolicyItems="true"
        jamfPolicyItemsSetting="true"
    fi

    if [[ "${jamfPolicyItemsSetting}" == "true" ]]; then
        jamfPolicyItems=("${configuredJamfPolicyItems[@]}")
    else
        jamfPolicyItems=()
    fi
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Refresh Homebrew Execution User
# Returns: 0 if a resolvable logged-in user is available (and matches the user pinned for this run), 1 otherwise
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function refreshHomebrewExecutionUser() {
    currentLoggedInUser "false"

    # Never run Homebrew as a different user than the one resolved during pre-flight
    if [[ -n "${homebrewExecutionUser}" && "${loggedInUser}" != "${homebrewExecutionUser}" ]]; then
        errorOut "Console user changed from ${homebrewExecutionUser} to ${loggedInUser}; not running Homebrew as a different user"
        loggedInUser="${homebrewExecutionUser}"
        return 1
    fi

    if isSystemConsoleUser "${loggedInUser}"; then
        return 1
    fi

    if ! /usr/bin/id -u "${loggedInUser}" >/dev/null 2>&1; then
        return 1
    fi

    updateLoggedInUserDetails

    # Non-admin users can't write to /Applications, so Homebrew would prompt for sudo
    if /usr/sbin/dseditgroup -o checkmember -m "${loggedInUser}" admin >/dev/null 2>&1; then
        loggedInUserIsAdmin="true"
    else
        loggedInUserIsAdmin="false"
    fi

    return 0
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Detect Effective Homebrew Binary
# Returns: Path to Homebrew binary on stdout, or empty if unavailable
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function detectHomebrewBinary() {
    if [[ -n "${brewPath}" ]]; then
        if [[ -x "${brewPath}" ]]; then
            print -r -- "${brewPath}"
        fi
        return 0
    fi

    if [[ -x "/opt/homebrew/bin/brew" ]]; then
        print -r -- "/opt/homebrew/bin/brew"
        return 0
    fi

    if [[ -x "/usr/local/bin/brew" ]]; then
        print -r -- "/usr/local/bin/brew"
        return 0
    fi

    print -r -- ""
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Resolve git for Homebrew
# Sets homebrewGitPath (empty when no usable git is found)
# Returns: 0 if git is found, 1 otherwise
# Uses `-x` tests only; never runs /usr/bin/git, whose CLT stub would prompt the logged-in user
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function resolveHomebrewGitPath() {
    local developerDirectory=""
    local candidatePath=""
    local -a candidatePaths=()

    homebrewGitPath=""

    developerDirectory="$( /usr/bin/xcode-select -print-path 2>/dev/null )"
    if [[ -n "${developerDirectory}" && "${developerDirectory}" != "/" ]]; then
        candidatePaths+=("${developerDirectory}/usr/bin/git")
    fi

    candidatePaths+=(
        "/Library/Developer/CommandLineTools/usr/bin/git"
        "/Applications/Xcode.app/Contents/Developer/usr/bin/git"
    )

    # A brewed git also satisfies Homebrew (`${effectiveBrewPath:h:h}` of an empty path is ".", so skip it)
    if [[ -n "${effectiveBrewPath}" ]]; then
        candidatePaths+=("${effectiveBrewPath:h:h}/bin/git")
    fi

    for candidatePath in "${candidatePaths[@]}"; do
        if [[ -f "${candidatePath}" && -x "${candidatePath}" ]]; then
            homebrewGitPath="${candidatePath}"
            return 0
        fi
    done

    return 1
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Check Whether Command Line Tools Bootstrap Is Expected
# Returns: 0 when the setting is enabled, Homebrew work is selected (Homebrew items or the
# Installomator `homebrew` label), and git is missing; 1 otherwise
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function isCommandLineToolsBootstrapExpected() {
    if [[ "${homebrewAutoInstallCommandLineTools:l}" != "true" || "${enableHomebrewItems:l}" != "true" ]]; then
        return 1
    fi

    if [[ ${#selectedHomebrewItems[@]} -eq 0 && ${selectedInstallomatorLabels[(Ie)homebrew]} -eq 0 ]]; then
        return 1
    fi

    if resolveHomebrewGitPath; then
        return 1
    fi

    return 0
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Build Command Line Tools Inspect Mode Item
# Input: guiIndex
# Output: Inspect Mode item JSON; completes when commandLineToolsInspectMarkerFile appears
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function buildCommandLineToolsInspectItemJSON() {
    local guiIndex="$1"

    print -r -- "{
            \"id\": \"commandLineTools\",
            \"displayName\": \"Command Line Tools (for Homebrew)\",
            \"guiIndex\": ${guiIndex},
            \"paths\": [\"$(escapeJSONString "${commandLineToolsInspectMarkerFile}")\"],
            \"icon\": \"SF=terminal\"
        }"
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Mark Command Line Tools Inspect Mode Item Complete
# Writes the marker (root-owned runtime directory) only once git is available, so a failed install
# leaves the row waiting like any other failed item; git from Xcode or brew also completes it
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function markCommandLineToolsInspectItemComplete() {
    if [[ -z "${commandLineToolsInspectMarkerFile}" || -e "${commandLineToolsInspectMarkerFile}" ]]; then
        return 0
    fi

    if resolveHomebrewGitPath; then
        : > "${commandLineToolsInspectMarkerFile}" 2>/dev/null
    fi
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Normalize Homebrew Item Availability
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function normalizeHomebrewItems() {
    local homebrewItemsSetting="${enableHomebrewItems:l}"
    local commandLineToolsSetting="${homebrewAutoInstallCommandLineTools:l}"
    local detectedBrewPath=""
    local filteredItemCount=0
    local item=""
    local -a normalizedHomebrewItems=()

    if [[ "${homebrewItemsSetting}" != "true" && "${homebrewItemsSetting}" != "false" ]]; then
        warning "Invalid enableHomebrewItems value '${enableHomebrewItems}'; defaulting to true"
        enableHomebrewItems="true"
        homebrewItemsSetting="true"
    fi

    if [[ "${commandLineToolsSetting}" != "true" && "${commandLineToolsSetting}" != "false" ]]; then
        warning "Invalid homebrewAutoInstallCommandLineTools value '${homebrewAutoInstallCommandLineTools}'; defaulting to true"
        homebrewAutoInstallCommandLineTools="true"
    fi

    if [[ "${homebrewItemsSetting}" != "true" ]]; then
        homebrewItems=()
        effectiveBrewPath=""
        return 0
    fi

    homebrewItems=("${configuredHomebrewItems[@]}")

    if [[ ${#homebrewItems[@]} -eq 0 ]]; then
        preFlight "No Homebrew items configured"
        effectiveBrewPath=""
        return 0
    fi

    detectedBrewPath="$(detectHomebrewBinary)"
    if [[ -z "${detectedBrewPath}" && -n "${brewPath}" ]]; then
        warning "Configured Homebrew path is unavailable or not executable: ${brewPath}"
        warning "Homebrew items will be hidden from this run until Homebrew is installed"
        homebrewItems=()
        effectiveBrewPath=""
        return 0
    fi

    if [[ -z "${detectedBrewPath}" ]]; then
        # Keep Homebrew items; the Installomator 'homebrew' label runs first and installs brew (see finalizeDeferredHomebrewItems)
        warning "Homebrew binary not found at /opt/homebrew/bin/brew or /usr/local/bin/brew"
        preFlight "Homebrew items will run after the Installomator 'homebrew' label installs Homebrew"
        homebrewItemsDeferred="true"
        effectiveBrewPath=""
    else
        effectiveBrewPath="${detectedBrewPath}"
        preFlight "Homebrew binary found at ${effectiveBrewPath}"

        if [[ "${effectiveBrewPath:h:h}" != "${homebrewPrefix}" ]]; then
            warning "Homebrew binary ${effectiveBrewPath} does not match validation prefix ${homebrewPrefix}; skip and completion checks for Homebrew items may be wrong"
        fi

        # Log only; Command Line Tools install waits until first Homebrew use so the selection dialog isn't delayed
        if resolveHomebrewGitPath; then
            preFlight "git available for Homebrew at ${homebrewGitPath}"
        elif [[ "${homebrewAutoInstallCommandLineTools:l}" == "true" ]]; then
            warning "git not found; will install Command Line Tools before first Homebrew use"
        else
            warning "git not found; brew update and third-party taps are unavailable (homebrewAutoInstallCommandLineTools=false)"
        fi
    fi

    if ! refreshHomebrewExecutionUser; then
        warning "No logged-in user is available to run Homebrew; hiding Homebrew items from this run"
        homebrewItems=()
        effectiveBrewPath=""
        homebrewItemsDeferred="false"
        return 0
    fi

    homebrewExecutionUser="${loggedInUser}"

    if [[ "${loggedInUserIsAdmin}" == "false" ]]; then
        preFlight "Homebrew items will run as ${loggedInUser} (non-admin; casks install to ~/Applications; steps requiring sudo fail fast)"
    else
        preFlight "Homebrew items will run as ${loggedInUser}"
    fi

    for item in "${configuredHomebrewItems[@]}"; do
        parseHomebrewItem "${item}"

        if [[ "${itemBrewMode}" != "cask" && "${itemBrewMode}" != "formula" ]]; then
            errorOut "Configured Homebrew item '${itemHomebrewID}' (${itemDisplayName}) has an invalid prefix; use 'cask:' or 'formula:'"
            ((filteredItemCount++))
            continue
        fi

        if [[ -z "${itemBrewToken}" || "${itemBrewToken}" == "${itemHomebrewID}" ]]; then
            errorOut "Configured Homebrew item '${itemHomebrewID}' (${itemDisplayName}) is missing a package token; hiding it from this run"
            ((filteredItemCount++))
            continue
        fi

        normalizedHomebrewItems+=("${item}")
    done

    homebrewItems=("${normalizedHomebrewItems[@]}")
    preFlight "Homebrew item validation complete: ${#homebrewItems[@]} available, ${filteredItemCount} filtered"
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Finalize Deferred Homebrew Items
# Runs after normalizeInstallomatorLabels(); Homebrew items deferred because brew is missing need the
# Installomator `homebrew` label to install it, so hide them when that label is unavailable for this run
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function finalizeDeferredHomebrewItems() {
    if [[ "${homebrewItemsDeferred}" != "true" ]]; then
        return 0
    fi

    if [[ "$(getItemType "homebrew")" != "installomator" ]]; then
        warning "Installomator 'homebrew' label is unavailable for this run; Homebrew items will be hidden until Homebrew is installed"
        homebrewItems=()
        homebrewItemsDeferred="false"
        return 0
    fi

    preFlight "Homebrew items deferred: ${#homebrewItems[@]} will run after the Installomator 'homebrew' label"
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Check Configured Homebrew Item
# Input: Item ID
# Output: 0 if item exists in configuredHomebrewItems, 1 otherwise
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function isConfiguredHomebrewItem() {
    local itemID="$1"
    local item

    for item in "${configuredHomebrewItems[@]}"; do
        local parts=("${(@s: | :)item}")
        if [[ "${parts[1]}" == "${itemID}" ]]; then
            return 0
        fi
    done

    return 1
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Check Configured Jamf Policy Item
# Input: Item ID
# Output: 0 if item exists in configuredJamfPolicyItems, 1 otherwise
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function isConfiguredJamfPolicyItem() {
    local itemID="$1"
    local item

    for item in "${configuredJamfPolicyItems[@]}"; do
        local parts=("${(@s: | :)item}")
        if [[ "${parts[1]}" == "${itemID}" ]]; then
            return 0
        fi
    done

    return 1
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Check Configured Installomator Label
# Input: Item ID
# Output: 0 if item exists in configuredInstallomatorLabels, 1 otherwise
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function isConfiguredInstallomatorLabel() {
    local itemID="$1"
    local item

    for item in "${configuredInstallomatorLabels[@]}"; do
        local parts=("${(@s: | :)item}")
        if [[ "${parts[1]}" == "${itemID}" ]]; then
            return 0
        fi
    done

    return 1
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Get All Item IDs
# Returns: Array of all item identifiers (labels + triggers)
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function getAllItemIDs() {
    local allIDs=()
    
    # Add Installomator labels
    for item in "${installomatorLabels[@]}"; do
        local parts=("${(@s: | :)item}")
        allIDs+=("${parts[1]}")
    done
    
    # Add Jamf policy triggers
    for item in "${jamfPolicyItems[@]}"; do
        local parts=("${(@s: | :)item}")
        allIDs+=("${parts[1]}")
    done

    # Add Homebrew item IDs
    for item in "${homebrewItems[@]}"; do
        local parts=("${(@s: | :)item}")
        allIDs+=("${parts[1]}")
    done
    
    print -r -- "${allIDs[@]}"
}

function getAllItemIDsCSV() {
    local allIDs=()

    allIDs=($(getAllItemIDs))
    print -r -- "${(j:,:)allIDs}"
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Warn on Duplicate Item IDs
# getItemType() returns the first match (Installomator, then Jamf, then Homebrew), so an ID configured
# in more than one array always resolves to the earlier type
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function warnDuplicateItemIDs() {
    local -A seenItemIDs=()
    local item=""
    local itemID=""
    local itemSource=""
    local -a parts=()

    for itemSource in configuredInstallomatorLabels configuredJamfPolicyItems configuredHomebrewItems; do
        for item in "${(@P)itemSource}"; do
            parts=("${(@s: | :)item}")
            itemID="${parts[1]}"
            [[ -z "${itemID}" ]] && continue

            if [[ -n "${seenItemIDs[${itemID}]}" ]]; then
                warning "Item ID '${itemID}' is configured in both ${seenItemIDs[${itemID}]} and ${itemSource}; only the ${seenItemIDs[${itemID}]} entry will be used"
            else
                seenItemIDs[${itemID}]="${itemSource}"
            fi
        done
    done
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Get Item Type
# Input: Item ID
# Output: "installomator" or "jamf" or empty string if not found
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function getItemType() {
    local itemID="$1"
    
    # Check Installomator labels
    for item in "${installomatorLabels[@]}"; do
        local parts=("${(@s: | :)item}")
        if [[ "${parts[1]}" == "${itemID}" ]]; then
            print -r -- "installomator"
            return 0
        fi
    done
    
    # Check Jamf policy items
    for item in "${jamfPolicyItems[@]}"; do
        local parts=("${(@s: | :)item}")
        if [[ "${parts[1]}" == "${itemID}" ]]; then
            print -r -- "jamf"
            return 0
        fi
    done

    # Check Homebrew items
    for item in "${homebrewItems[@]}"; do
        local parts=("${(@s: | :)item}")
        if [[ "${parts[1]}" == "${itemID}" ]]; then
            print -r -- "homebrew"
            return 0
        fi
    done
    
    print -r -- ""
    return 1
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Get Item Configuration
# Input: Item ID
# Output: Full configuration string
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function getItemConfig() {
    local itemID="$1"
    
    # Check Installomator labels
    for item in "${installomatorLabels[@]}"; do
        local parts=("${(@s: | :)item}")
        if [[ "${parts[1]}" == "${itemID}" ]]; then
            print -r -- "${item}"
            return 0
        fi
    done
    
    # Check Jamf policy items
    for item in "${jamfPolicyItems[@]}"; do
        local parts=("${(@s: | :)item}")
        if [[ "${parts[1]}" == "${itemID}" ]]; then
            print -r -- "${item}"
            return 0
        fi
    done

    # Check Homebrew items
    for item in "${homebrewItems[@]}"; do
        local parts=("${(@s: | :)item}")
        if [[ "${parts[1]}" == "${itemID}" ]]; then
            print -r -- "${item}"
            return 0
        fi
    done
    
    print -r -- ""
    return 1
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Completion Report Helpers
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function escapeJSONString() {
    local value="$1"

    value="${value//\\/\\\\}"
    value="${value//\"/\\\"}"
    value="${value//$'\n'/\\n}"
    value="${value//$'\r'/\\r}"
    value="${value//$'\t'/\\t}"

    print -r -- "${value}"
}

function buildJSONStringArray() {
    local value=""
    local jsonOutput=""
    local separator=""

    for value in "$@"; do
        [[ -z "${value}" ]] && continue
        jsonOutput="${jsonOutput}${separator}        \"$(escapeJSONString "${value}")\""
        separator=$',\n'
    done

    print -r -- "${jsonOutput}"
}

function getHomebrewCacheDirectory() {
    if [[ -n "${loggedInUserHomeDirectory}" ]]; then
        print -r -- "${loggedInUserHomeDirectory}/Library/Caches/Homebrew"
    else
        print -r -- ""
    fi
}

# Shared `env` prefix for every brew command run as the logged-in user
# HOMEBREW_NO_SUDO=1 makes brew fail instead of prompting for a password (e.g., non-admin or EPM-managed sudo)
# HOMEBREW_NO_INSTALL_CLEANUP=1 stops install-time `brew cleanup` from pruning other Cellar formulae and the user's caches
function setHomebrewCommandEnvironment() {
    homebrewCommandEnvironment=(
        /usr/bin/env
        HOME="${loggedInUserHomeDirectory}"
        USER="${loggedInUser}"
        LOGNAME="${loggedInUser}"
        XDG_CACHE_HOME="${loggedInUserHomeDirectory}/Library/Caches"
        HOMEBREW_CACHE="$(getHomebrewCacheDirectory)"
        NONINTERACTIVE=1
        HOMEBREW_NO_SUDO=1
        HOMEBREW_NO_INSTALL_CLEANUP=1
        HOMEBREW_NO_ENV_HINTS=1
    )
}

function isValidationPathPresent() {
    local validationPath="$1"

    [[ -n "${validationPath}" && -e "${validationPath}" ]]
}

function addCompletionReportRecord() {
    local displayName="$1"
    local statusKey="$2"
    local dialogStatus="$3"
    local iconURL="$4"
    local subtitle="$5"
    local statusText="$6"

    [[ -z "${iconURL}" ]] && iconURL="${mainDialogIcon}"

    completionReportRecords+=("${displayName}"$'\t'"${statusKey}"$'\t'"${dialogStatus}"$'\t'"${iconURL}"$'\t'"${subtitle}"$'\t'"${statusText}")
}

function buildCompletionReportListItemsJSON() {
    if [[ ${#completionReportRecords[@]} -eq 0 ]]; then
        print -r -- "[]"
        return 0
    fi

    local -a sortedRecords
    sortedRecords=("${(@f)$(printf '%s\n' "${completionReportRecords[@]}" | LC_ALL=C sort -f)}")

    local record=""
    local displayName=""
    local statusKey=""
    local dialogStatus=""
    local iconURL=""
    local subtitle=""
    local statusText=""
    local escapedDisplayName=""
    local escapedIconURL=""
    local escapedSubtitle=""
    local escapedStatusText=""
    local listItemsJSON=""
    local separator=""

    for record in "${sortedRecords[@]}"; do
        IFS=$'\t' read -r displayName statusKey dialogStatus iconURL subtitle statusText <<< "${record}"

        escapedDisplayName=$(escapeJSONString "${displayName}")
        escapedIconURL=$(escapeJSONString "${iconURL}")
        escapedSubtitle=$(escapeJSONString "${subtitle}")
        escapedStatusText=$(escapeJSONString "${statusText}")

        listItemsJSON="${listItemsJSON}${separator}
        {\"title\":\"${escapedDisplayName}\",\"subtitle\":\"${escapedSubtitle}\",\"icon\":\"${escapedIconURL}\",\"status\":\"${dialogStatus}\",\"statustext\":\"${escapedStatusText}\",\"iconalpha\":1}"
        separator=","
    done

    print -r -- "[
${listItemsJSON}
    ]"
}



####################################################################################################
#
# swiftDialog Functions
#
####################################################################################################

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Validate / install swiftDialog (Thanks big bunches, @acodega!)
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function dialogInstall() {
    # Get the URL of the latest PKG From the Dialog GitHub repo
    dialogURL=$(curl -L --silent --fail --connect-timeout 10 --max-time 30 \
        "https://api.github.com/repos/swiftDialog/swiftDialog/releases/latest" \
        | awk -F '"' "/browser_download_url/ && /pkg\"/ { print \$4; exit }")

    # Validate URL was retrieved
    if [[ -z "${dialogURL}" ]]; then
        fatal "Failed to retrieve swiftDialog download URL from GitHub API"
    fi

    # Validate URL format
    if [[ ! "${dialogURL}" =~ ^https://github\.com/ ]]; then
        fatal "Invalid swiftDialog URL format: ${dialogURL}"
    fi

    # Expected Team ID of the downloaded PKG
    expectedDialogTeamID="PWA5E9TQ59"

    preFlight "Installing swiftDialog from ${dialogURL}..."

    # Create temporary working directory
    dialogTemporaryDirectory=$( mktemp -d "/private/tmp/${organizationScriptName}.XXXXXX" )
    if [[ -z "${dialogTemporaryDirectory}" || ! -d "${dialogTemporaryDirectory}" ]]; then
        fatal "Failed to create temporary working directory for swiftDialog installation"
    fi

    # Download the installer package with timeouts
    if ! curl --location --silent --fail --connect-timeout 10 --max-time 60 \
             "$dialogURL" -o "${dialogTemporaryDirectory}/Dialog.pkg"; then
        rm -Rf "${dialogTemporaryDirectory}"
        dialogTemporaryDirectory=""
        fatal "Failed to download swiftDialog package"
    fi

    # Verify the download (require Gatekeeper acceptance and notarization before trusting the Team ID)
    local spctlOutput
    spctlOutput=$( spctl -a -vv -t install "${dialogTemporaryDirectory}/Dialog.pkg" 2>&1 )
    teamID=""
    if [[ "${spctlOutput}" == *": accepted"* && "${spctlOutput}" == *"source=Notarized Developer ID"* ]]; then
        teamID=$( print -r -- "${spctlOutput}" | awk '/origin=/ {print $NF }' | tr -d '()' )
    else
        warning "swiftDialog package was not accepted by Gatekeeper as a notarized Developer ID package"
    fi

    # Install the package if Team ID validates
    if [[ "$expectedDialogTeamID" == "$teamID" ]]; then

        if ! installer -pkg "${dialogTemporaryDirectory}/Dialog.pkg" -target /; then
            rm -Rf "${dialogTemporaryDirectory}"
            dialogTemporaryDirectory=""
            fatal "swiftDialog package installation failed"
        fi
        sleep 2
        dialogVersion=$( "${dialogBinary}" --version 2>/dev/null )
        preFlight "swiftDialog version ${dialogVersion} installed; proceeding..."

    else

        # Display a so-called "simple" dialog if Team ID fails to validate (as the logged-in user, when available)
        currentLoggedInUser "false"
        if isSystemConsoleUser "${loggedInUser}"; then
            loggedInUser=""
        fi
        runAsUser "${loggedInUser}" /usr/bin/osascript -e 'display dialog "Please advise your Support Representative of the following error:\r\r• Dialog Team ID verification failed\r\r" with title "'"${humanReadableScriptName}"' Error" buttons {"Close"} with icon caution'
        exit "1"

    fi

    # Remove the temporary working directory when done
    rm -Rf "${dialogTemporaryDirectory}"
    dialogTemporaryDirectory=""

}

function dialogCheck() {

    # Check for Dialog and install if not found
    if [[ ! -d "${dialogAppBundle}" ]]; then

        preFlight "swiftDialog not found; installing …"
        dialogInstall
        dialogVersion=$( [[ -x "${dialogBinary}" ]] && "${dialogBinary}" --version 2>/dev/null )
        if [[ -z "${dialogVersion}" ]] || ! is-at-least "${swiftDialogMinimumRequiredVersion}" "${dialogVersion}"; then
            fatal "swiftDialog still not found; are downloads from GitHub blocked on this Mac?"
        fi

    else

        dialogVersion=$( [[ -x "${dialogBinary}" ]] && "${dialogBinary}" --version 2>/dev/null )
        if [[ -z "${dialogVersion}" ]] || ! is-at-least "${swiftDialogMinimumRequiredVersion}" "${dialogVersion}"; then

            preFlight "swiftDialog version '${dialogVersion}' found but swiftDialog ${swiftDialogMinimumRequiredVersion} or newer is required; updating …"
            dialogInstall
            dialogVersion=$( [[ -x "${dialogBinary}" ]] && "${dialogBinary}" --version 2>/dev/null )
            if [[ -z "${dialogVersion}" ]] || ! is-at-least "${swiftDialogMinimumRequiredVersion}" "${dialogVersion}"; then
                fatal "Unable to update swiftDialog; are downloads from GitHub blocked on this Mac?"
            fi

        else

            preFlight "swiftDialog version ${dialogVersion} found; proceeding …"

        fi

    fi

}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Formatted Elapsed Time
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function formattedElapsedTime() {
    /usr/bin/printf '%dh:%dm:%ds\n' $((SECONDS/3600)) $((SECONDS%3600/60)) $((SECONDS%60))
}

# Root-owned (755) per-run directory: the logged-in user can own and read hand-off files inside it,
# but can't delete or replace them with symlinks (as they could in sticky /var/tmp)
function createDialogRuntimeDirectory() {
    if [[ -n "${dialogRuntimeDirectory}" && -d "${dialogRuntimeDirectory}" ]]; then
        return 0
    fi

    dialogRuntimeDirectory=$( /usr/bin/mktemp -d "/var/tmp/${organizationScriptName}.XXXXXX" )
    if [[ -z "${dialogRuntimeDirectory}" || ! -d "${dialogRuntimeDirectory}" ]]; then
        fatal "Failed to create Dialog runtime directory"
    fi

    if ! /bin/chmod 755 "${dialogRuntimeDirectory}" 2>/dev/null; then
        fatal "Failed to set permissions on Dialog runtime directory"
    fi

    info "Dialog runtime directory created at ${dialogRuntimeDirectory}"
}

function createDialogCommandFile() {
    createDialogRuntimeDirectory

    dialogCommandFile="${dialogRuntimeDirectory}/commandFile"
    if ! : > "${dialogCommandFile}" 2>/dev/null; then
        fatal "Failed to create Dialog command file"
    fi

    if [[ -n "${loggedInUser}" ]]; then
        if ! /bin/chmod 600 "${dialogCommandFile}" 2>/dev/null; then
            fatal "Failed to set permissions on Dialog command file for ${loggedInUser}."
        fi

        if ! /usr/sbin/chown "${loggedInUser}" "${dialogCommandFile}" 2>/dev/null; then
            fatal "Failed to set ownership on Dialog command file for ${loggedInUser}."
        fi
    fi

    info "Dialog command file created at ${dialogCommandFile}"
}

function removeDialogCommandFile() {
    if [[ -n "${dialogCommandFile}" && -e "${dialogCommandFile}" ]]; then
        rm -f -- "${dialogCommandFile}" 2>/dev/null
    fi

    dialogCommandFile=""
}

function closeInspectMode() {
    local reason="${1:-cleanup}"
    local gracefulWait="${2:-5}"
    local waitCount=0

    if [[ -n "${dialogCommandFile}" && -e "${dialogCommandFile}" ]]; then
        info "Requesting Inspect Mode to quit via command file (${reason})"
        runAsUser "${loggedInUser}" /bin/sh -c '/bin/echo "quit:" >> "$1"' _ "${dialogCommandFile}" 2>/dev/null || warning "Failed to write quit command to Dialog command file"
    fi

    if [[ -n "${dialogPID}" ]]; then
        while kill -0 "${dialogPID}" 2>/dev/null && (( waitCount < gracefulWait )); do
            /bin/sleep 1
            ((waitCount++))
        done

        if kill -0 "${dialogPID}" 2>/dev/null; then
            warning "Inspect Mode wrapper PID ${dialogPID} did not exit after ${gracefulWait} seconds; terminating"
            kill "${dialogPID}" 2>/dev/null || true
            /bin/sleep 1
        fi
    fi

    dialogPID=""
    removeDialogCommandFile
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Quit Script (thanks, @bartreadon!)
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function quitScript() {
    exitCode="${1:-0}"
    
    notice "Exiting …"
    
    if [[ -n "${dialogPID}" || ( -n "${dialogCommandFile}" && -e "${dialogCommandFile}" ) ]]; then
        closeInspectMode "script exit"
    fi
    
    cleanup
    
    info "Total Elapsed Time: $(formattedElapsedTime)"
    info "So long!"
    
    exit "${exitCode}"
}



####################################################################################################
#
# Pre-flight Checks
#
####################################################################################################

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Pre-flight Check: Client-side Logging
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

if [[ ! -f "${scriptLog}" ]]; then
    /usr/bin/touch "${scriptLog}"
    if [[ -f "${scriptLog}" ]]; then
        /bin/chmod 640 "${scriptLog}"
        preFlight "Created specified scriptLog: ${scriptLog}"
    else
        fatal "Unable to create specified scriptLog '${scriptLog}'; exiting.\n\n(Is this script running as 'root' ?)"
    fi
fi

# Check and rotate log if exceeds max size
logSize=$(/usr/bin/stat -f%z "${scriptLog}" 2>/dev/null || /bin/echo "0")
maxLogSize=$((10 * 1024 * 1024))  # 10MB

if (( logSize > maxLogSize )); then
    preFlight "Log file exceeds ${maxLogSize} bytes; rotating"
    if /bin/mv "${scriptLog}" "${scriptLog}.$(/bin/date +%s).old" 2>/dev/null; then
        /usr/bin/touch "${scriptLog}" && /bin/chmod 640 "${scriptLog}"
        preFlight "Log file rotated"

        # Keep only the three newest rotated logs
        rotatedLogs=( "${scriptLog}".*.old(N.Om) )
        if (( ${#rotatedLogs} > 3 )); then
            /bin/rm -f -- "${(@)rotatedLogs[1,-4]}"
            preFlight "Removed $(( ${#rotatedLogs} - 3 )) older rotated log(s)"
        fi
    else
        warning "Unable to rotate log file"
    fi
fi



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Pre-flight Check: Logging Preamble
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

preFlight "\n\n###\n# $humanReadableScriptName (${scriptVersion})\n# https://snelson.us/sym\n###\n"
preFlight "Initiating …"



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Pre-flight Check: Confirm script is running as root
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

if [[ $(/usr/bin/id -u) -ne 0 ]]; then
    fatal "This script must be run as root; exiting."
fi

preFlight "Running as root; proceeding …"

case "${operationMode}" in
    interactive|silent ) ;;
    * ) fatal "Invalid operationMode '${operationMode}'; expected 'interactive' or 'silent'" ;;
esac

dialogHeight="${dialogHeight//[[:space:]]/}"
if [[ "${dialogHeight}" =~ ^[0-9]+$ ]] && (( 10#${dialogHeight} > 0 )); then
    dialogHeight="$(( 10#${dialogHeight} ))"
else
    warning "Invalid dialogHeight '${dialogHeight}'; using default 675"
    dialogHeight="675"
fi

# Selection dialog title (Parameter 6) and message (Parameter 7): trim leading/trailing whitespace;
# whitespace-only title falls back to humanReadableScriptName, whitespace-only message uses the built-in greeting
selectionDialogTitle="${selectionDialogTitle#"${selectionDialogTitle%%[![:space:]]*}"}"
selectionDialogTitle="${selectionDialogTitle%"${selectionDialogTitle##*[![:space:]]}"}"
if [[ -z "${selectionDialogTitle}" ]]; then
    selectionDialogTitle="${humanReadableScriptName}"
fi

selectionDialogMessage="${selectionDialogMessage#"${selectionDialogMessage%%[![:space:]]*}"}"
selectionDialogMessage="${selectionDialogMessage%"${selectionDialogMessage##*[![:space:]]}"}"

if [[ "${operationMode}" == "interactive" ]]; then
    if [[ "${selectionDialogTitle}" != "${humanReadableScriptName}" ]]; then
        info "Using custom selection dialog title: ${selectionDialogTitle}"
    fi
    if [[ -n "${selectionDialogMessage}" ]]; then
        info "Using custom selection dialog message (Parameter 7)"
    fi
fi



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Pre-flight Check: Validate swiftDialog
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

dialogCheck



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Pre-flight Check: Normalize Jamf Policy Item Availability
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

normalizeJamfPolicyItems

if [[ "${enableJamfPolicyItems:l}" == "true" ]]; then
    preFlight "Jamf policy items enabled (${#jamfPolicyItems[@]} configured)"
else
    preFlight "Jamf policy items disabled by configuration"
fi



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Pre-flight Check: Validate Logged-in System Accounts (Interactive Mode)
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

if [[ "${operationMode}" != "silent" ]]; then
    maxWait=120
    counter=0

    preFlight "Check for Logged-in System Accounts …"
    currentLoggedInUser

    until ! isSystemConsoleUser "${loggedInUser}"; do
        if [[ "${counter}" -ge "${maxWait}" ]]; then
            fatal "No valid user logged in after ${maxWait} seconds; exiting."
        fi
        sleep 1
        ((counter++))
        currentLoggedInUser
        preFlight "Logged-in User Counter: ${counter}"
    done

    if ! /usr/bin/id -u "${loggedInUser}" >/dev/null 2>&1; then
        fatal "Logged-in GUI user '${loggedInUser}' is not resolvable; exiting."
    fi

    updateLoggedInUserDetails
    preFlight "Current Logged-in User First Name (ID): ${loggedInUserFirstname} (${loggedInUserID})"
    preFlight "Validated logged-in GUI user '${loggedInUser}'."
else
    preFlight "Silent mode enabled; skipping logged-in GUI user pre-flight check."
fi



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Pre-flight Check: Normalize Homebrew Item Availability
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

normalizeHomebrewItems

if [[ "${enableHomebrewItems:l}" == "true" ]]; then
    preFlight "Homebrew items enabled (${#homebrewItems[@]} configured for this run)"
else
    preFlight "Homebrew items disabled by configuration"
fi



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Pre-flight Check: Validate Installomator Labels
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

normalizeInstallomatorLabels



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Pre-flight Check: Finalize Deferred Homebrew Items
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

finalizeDeferredHomebrewItems



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Pre-flight Check: Validate Jamf Binary (if Jamf policy items configured)
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

if [[ ${#jamfPolicyItems[@]} -gt 0 ]]; then
    if [[ ! -x "${jamfBinary}" ]]; then
        warning "Jamf binary not found at ${jamfBinary}"
        warning "Jamf policy items will be skipped"
        jamfPolicyItems=()
    else
        preFlight "Jamf binary found at ${jamfBinary}"
    fi
fi



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Pre-flight Check: Duplicate Item IDs
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

warnDuplicateItemIDs



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Pre-flight Check: Complete
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

preFlight "Pre-flight checks complete!"



####################################################################################################
#
# Inspect Mode Configuration Functions
#
####################################################################################################

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Create swiftDialog Inspect Mode Configuration
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function createSYMLiteInspectConfig() {
    local totalItems=${#selectedItems[@]}
    local dialogTitle=""
    local messageText
    local cachePathsJSON
    local sideMessageJSON
    local logMonitorJSON=""
    local -a cachePaths=()
    local -a sideMessages=()
    local hasInstallomator="false"
    local hasJamf="false"
    local hasHomebrew="false"

    createDialogRuntimeDirectory

    dialogInspectModeJSONFile="${dialogRuntimeDirectory}/inspectConfig.json"
    if ! : > "${dialogInspectModeJSONFile}" 2>/dev/null; then
        fatal "Failed to create Dialog inspect config file"
    fi
    
    # Build items array JSON with guiIndex
    local itemsJSON=""
    local -a itemJSONBlocks=()
    local guiIndex=0
    local commandLineToolsRowPending="false"

    # Command Line Tools row sits where the bootstrap runs: before the `homebrew` label or the first Homebrew item
    commandLineToolsInspectMarkerFile=""
    if isCommandLineToolsBootstrapExpected; then
        commandLineToolsInspectMarkerFile="${dialogRuntimeDirectory}/commandLineToolsComplete"
        commandLineToolsRowPending="true"
        ((totalItems++))
    fi

    for itemID in "${selectedItems[@]}"; do
        local itemType
        itemType=$(getItemType "${itemID}")

        local itemConfig
        itemConfig=$(getItemConfig "${itemID}")

        if [[ "${commandLineToolsRowPending}" == "true" && "${itemType}" == "homebrew" ]]; then
            itemJSONBlocks+=("$(buildCommandLineToolsInspectItemJSON "${guiIndex}")")
            commandLineToolsRowPending="false"
            ((guiIndex++))
        fi

        if [[ "${itemType}" == "installomator" ]]; then
            parseInstallomatorItem "${itemConfig}"
            if [[ "${commandLineToolsRowPending}" == "true" && "${itemLabel}" == "homebrew" ]]; then
                itemJSONBlocks+=("$(buildCommandLineToolsInspectItemJSON "${guiIndex}")")
                commandLineToolsRowPending="false"
                ((guiIndex++))
            fi
            local jsonBlock="{
            \"id\": \"$(escapeJSONString "${itemLabel}")\",
            \"displayName\": \"$(escapeJSONString "${itemDisplayName}")\",
            \"guiIndex\": ${guiIndex},
            \"paths\": [\"$(escapeJSONString "${itemValidationPath}")\"],
            \"icon\": \"$(escapeJSONString "${itemIconURL}")\"
        }"
        elif [[ "${itemType}" == "jamf" ]]; then
            parseJamfPolicyItem "${itemConfig}"
            local jsonBlock="{
            \"id\": \"$(escapeJSONString "${itemTrigger}")\",
            \"displayName\": \"$(escapeJSONString "${itemDisplayName}")\",
            \"guiIndex\": ${guiIndex},
            \"paths\": [\"$(escapeJSONString "${itemValidationPath}")\"],
            \"icon\": \"$(escapeJSONString "${itemIconURL}")\"
        }"
        elif [[ "${itemType}" == "homebrew" ]]; then
            parseHomebrewItem "${itemConfig}"
            local jsonBlock="{
            \"id\": \"$(escapeJSONString "${itemHomebrewID}")\",
            \"displayName\": \"$(escapeJSONString "${itemDisplayName}")\",
            \"guiIndex\": ${guiIndex},
            \"paths\": [\"$(escapeJSONString "${itemValidationPath}")\"],
            \"icon\": \"$(escapeJSONString "${itemIconURL}")\"
        }"
        else
            warning "Unknown item type for ID: ${itemID}"
            continue
        fi
        
        itemJSONBlocks+=("${jsonBlock}")
        ((guiIndex++))
    done

    itemsJSON="${(pj:,\n        :)itemJSONBlocks}"

    [[ ${#selectedInstallomatorLabels[@]} -gt 0 ]] && hasInstallomator="true"
    [[ ${#selectedJamfPolicies[@]} -gt 0 ]] && hasJamf="true"
    [[ ${#selectedHomebrewItems[@]} -gt 0 ]] && hasHomebrew="true"

    cachePaths+=("/Library/Managed Installs/Cache")

    # Command Line Tools install runs first and takes minutes, so lead with its side message
    # (Preset 3 shows only the first side message; swiftDialog doesn't rotate them there)
    if [[ -n "${commandLineToolsInspectMarkerFile}" ]]; then
        sideMessages+=("Apple’s Command Line Tools for Homebrew can take several minutes to install (with no visible progress).")
    fi

    sideMessages+=("Thank you for your patience.")
    sideMessages+=("Progress is monitored by watching for files to appear.")
    sideMessages+=("Please wait while items are being processed.")
    sideMessages+=("Each item completes when its validation path appears.")
    sideMessages+=("This process may take several minutes.")
    sideMessages+=("The installation will complete automatically.")
    sideMessages+=("A restart may be required after completion.")

    if [[ "${hasInstallomator}" == "true" ]]; then
        logMonitorJSON='    "logMonitor": {
        "path": "'"$(escapeJSONString "${installomatorLog}")"'",
        "preset": "installomator",
        "autoMatch": true,
        "startFromEnd": true
    },'
        cachePaths+=("/Library/Application Support/Installomator/Downloads")
        sideMessages+=("Applications are being installed via Installomator.")
    fi

    if [[ "${hasJamf}" == "true" ]]; then
        cachePaths+=("/Library/Application Support/JAMF/Downloads")
        sideMessages+=("Policies are being executed via Jamf Pro.")
    fi

    if [[ "${hasHomebrew}" == "true" ]]; then
        [[ -n "${loggedInUserHomeDirectory}" ]] && cachePaths+=("${loggedInUserHomeDirectory}/Library/Caches/Homebrew")
        cachePaths+=("/Library/Caches/Homebrew")
        sideMessages+=("Approved Homebrew packages are being installed in the logged-in user context.")
    fi

    cachePathsJSON="$(buildJSONStringArray "${cachePaths[@]}")"
    sideMessageJSON="$(buildJSONStringArray "${sideMessages[@]}")"

    if [[ "${hasJamf}" == "true" && "${hasInstallomator}" != "true" && "${hasHomebrew}" != "true" ]]; then
        dialogTitle="Executing ${totalItems} Policy"
        [[ ${totalItems} -gt 1 ]] && dialogTitle="${dialogTitle}ies"
        messageText="Executing selected policies. Items complete when files appear at their validation paths."
    elif [[ "${hasJamf}" == "true" ]]; then
        dialogTitle="Processing ${totalItems} Item"
        [[ ${totalItems} -gt 1 ]] && dialogTitle="${dialogTitle}s"
        messageText="Processing selected software and policies. Items complete when files appear at their validation paths."
    else
        dialogTitle="Installing ${totalItems} Item"
        [[ ${totalItems} -gt 1 ]] && dialogTitle="${dialogTitle}s"
        messageText="Installing selected software. Items complete when files appear at their validation paths."
    fi

    # Short dialogs (Parameter 8 below 500) use Preset 3 (Compact) instead of the organization's preset,
    # sized to match the selection and completion dialogs (swiftDialog needs both width and height)
    local inspectPreset="${organizationPreset}"
    local inspectWindowSizeJSON=""
    local inspectButton1TextJSON='    "button1text": "Please wait...",'
    if [[ ${dialogHeight} -lt 500 ]]; then
        inspectPreset="3"
        # Preset 3 prefers config `button1text` over `autoEnableButtonText`, so omit it to let "Continue" appear on completion
        inspectButton1TextJSON=""
        inspectWindowSizeJSON="    \"width\": 900,
    \"height\": ${dialogHeight},"
        info "dialogHeight ${dialogHeight} is less than 500; using Inspect Mode Preset 3 (Compact) at 900x${dialogHeight}"
    fi
    
    # Create the full JSON configuration
    # Note: Inspect Mode uses dual monitoring when Installomator items are selected:
    # - logMonitor: Parses Installomator.log for rich status updates (Installomator labels only)
    # - paths: Watches file system via FSEvents for completion detection (all item types)
    if ! /bin/cat > "${dialogInspectModeJSONFile}" <<EOF
{
    "preset": "preset${inspectPreset}",
    "title": "$(escapeJSONString "${dialogTitle}")",
    "message": "$(escapeJSONString "${messageText}")",
    "icon": "$(escapeJSONString "${mainDialogIcon}")",
    "overlayicon": "$(escapeJSONString "${organizationOverlayiconURL}")",
    "iconsize": 120,
    "size": "compact",
${inspectWindowSizeJSON}
    "options": {
        "moveable": true,
        "windowbuttons": "min"
    },
${logMonitorJSON}
    "cachePaths": [
${cachePathsJSON}
    ],
    "scanInterval": 2,
    "sideMessage": [
${sideMessageJSON}
    ],
    "sideInterval": 8,
    "highlightColor": "#51a3ef",
${inspectButton1TextJSON}
    "button1disabled": true,
    "autoEnableButton": true,
    "autoEnableButtonText": "Continue",
    "items": [
        ${itemsJSON}
    ]
}
EOF
    then
        fatal "Failed to create Dialog inspect config file"
    else
        info "Dialog inspect config file created at ${dialogInspectModeJSONFile}"
    fi
    
    # Validate JSON with built-in macOS tooling.
    # `plutil -lint` only validates property lists, not raw JSON.
    local jsonValidationError
    jsonValidationError=$(/usr/bin/plutil -convert json -o /dev/null "${dialogInspectModeJSONFile}" 2>&1)
    if [[ $? -ne 0 ]]; then
        fatal "Dialog inspect config JSON is malformed: ${jsonValidationError}"
    else
        info "Dialog inspect config JSON validated successfully"
    fi

    return 0
}

function prepareInspectConfigForUser() {
    if [[ -z "${dialogInspectModeJSONFile}" || ! -e "${dialogInspectModeJSONFile}" ]]; then
        fatal "Dialog inspect config file is unavailable for user handoff."
    fi

    if [[ -z "${loggedInUser}" ]]; then
        fatal "No logged-in user available to receive Dialog inspect config."
    fi

    if ! /bin/chmod 600 "${dialogInspectModeJSONFile}" 2>/dev/null; then
        fatal "Failed to set permissions on Dialog inspect config for ${loggedInUser}."
    fi

    if ! /usr/sbin/chown "${loggedInUser}" "${dialogInspectModeJSONFile}" 2>/dev/null; then
        fatal "Failed to set ownership on Dialog inspect config for ${loggedInUser}."
    fi

    info "Dialog inspect config handed off to ${loggedInUser}."
}

function prepareCompletionDialogConfigForUser() {
    if [[ -z "${completionDialogJSONFile}" || ! -e "${completionDialogJSONFile}" ]]; then
        fatal "Completion dialog config file is unavailable for user handoff."
    fi

    if [[ -z "${loggedInUser}" ]]; then
        fatal "No logged-in user available to receive completion dialog config."
    fi

    if ! /bin/chmod 600 "${completionDialogJSONFile}" 2>/dev/null; then
        fatal "Failed to set permissions on completion dialog config for ${loggedInUser}."
    fi

    if ! /usr/sbin/chown "${loggedInUser}" "${completionDialogJSONFile}" 2>/dev/null; then
        fatal "Failed to set ownership on completion dialog config for ${loggedInUser}."
    fi

    info "Completion dialog config handed off to ${loggedInUser}."
}

function trimWhitespace() {
    local value="$1"

    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"

    print -r -- "${value}"
}

function trimSilentModeOuterQuotes() {
    local value="$1"
    local preserveNestedQuotes="${2:-false}"
    local quotePair=""
    local leftQuote=""
    local rightQuote=""
    local innerValue=""
    local -a quotePairs=(
        "\"|\""
        "'|'"
        $'\342\200\234|\342\200\235'
        $'\342\200\230|\342\200\231'
    )

    value="$(trimWhitespace "${value}")"
    [[ -z "${value}" ]] && {
        print -r -- ""
        return 0
    }

    for quotePair in "${quotePairs[@]}"; do
        leftQuote="${quotePair%%|*}"
        rightQuote="${quotePair#*|}"

        if [[ "${value}" == "${leftQuote}"*"${rightQuote}" ]]; then
            innerValue="${value#${leftQuote}}"
            innerValue="${innerValue%${rightQuote}}"

            if [[ "${preserveNestedQuotes:l}" == "true" ]] \
            && [[ "${innerValue}" == *"${leftQuote}"* || "${innerValue}" == *"${rightQuote}"* ]]; then
                continue
            fi

            value="$(trimWhitespace "${innerValue}")"
            break
        fi
    done

    print -r -- "${value}"
}

function normalizeSilentModeItemID() {
    local itemID="$1"

    itemID="$(trimWhitespace "${itemID}")"
    [[ -z "${itemID}" ]] && {
        print -r -- ""
        return 0
    }

    itemID="$(trimSilentModeOuterQuotes "${itemID}")"
    itemID="${itemID//[[:space:]]/}"

    print -r -- "${itemID}"
}

function normalizeSilentModeCSV() {
    local csv="$1"

    csv="$(trimWhitespace "${csv}")"
    [[ -z "${csv}" ]] && {
        print -r -- ""
        return 0
    }

    csv="$(trimSilentModeOuterQuotes "${csv}" "true")"

    print -r -- "${csv}"
}

function operationsCSVIsEmpty() {
    local csv=""
    local itemID=""

    csv="$(normalizeSilentModeCSV "$1")"
    [[ -z "${csv}" ]] && return 0

    # Treat separator-only or quoted-empty input (e.g., `,` or `"",""`) as empty
    for itemID in ${(s:,:)csv}; do
        [[ -n "$(normalizeSilentModeItemID "${itemID}")" ]] && return 1
    done

    return 0
}

####################################################################################################
#
# Selection Interface Functions
#
####################################################################################################

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Parse Operations CSV (silent mode selection; interactive mode allowlist)
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function parseOperationsCSV() {
    local csv="$1"
    selectedItems=()
    [[ -z "${csv}" ]] && return 0

    csv="$(normalizeSilentModeCSV "${csv}")"
    [[ -z "${csv}" ]] && return 0

    local itemID
    local originalItemID
    local unknownItemMessage=""
    for itemID in ${(s:,:)csv}; do
        originalItemID="${itemID}"
        itemID="$(normalizeSilentModeItemID "${itemID}")"
        [[ -z "${itemID}" ]] && continue
        
        # Validate item exists
        local itemType
        itemType=$(getItemType "${itemID}")
        if [[ -n "${itemType}" ]]; then
            # Add only if not already present
            if [[ ! " ${selectedItems[@]} " =~ " ${itemID} " ]]; then
                selectedItems+=("${itemID}")
            fi
        else
            if isConfiguredInstallomatorLabel "${itemID}"; then
                warning "Skipping CSV item '${itemID}': Installomator label is unavailable in ${organizationInstallomatorFile}"
            elif [[ "${enableJamfPolicyItems:l}" != "true" ]] && isConfiguredJamfPolicyItem "${itemID}"; then
                warning "Skipping CSV item '${itemID}': Jamf policy items are disabled"
            elif [[ ! -x "${jamfBinary}" ]] && isConfiguredJamfPolicyItem "${itemID}"; then
                warning "Skipping CSV item '${itemID}': Jamf binary unavailable at ${jamfBinary}"
            elif [[ "${enableHomebrewItems:l}" != "true" ]] && isConfiguredHomebrewItem "${itemID}"; then
                warning "Skipping CSV item '${itemID}': Homebrew items are disabled"
            elif isConfiguredHomebrewItem "${itemID}"; then
                warning "Skipping CSV item '${itemID}': Homebrew item is unavailable in this run"
            else
                if [[ "${itemID}" != "${originalItemID}" ]]; then
                    unknownItemMessage="Unknown item ID in CSV: '${originalItemID}' normalized to '${itemID}'. Item IDs must match configured identifiers exactly; remove extra quotes or formatting characters."
                else
                    unknownItemMessage="Unknown item ID in CSV: '${itemID}'. Item IDs must match configured identifiers exactly; remove extra quotes or formatting characters."
                fi
                warning "${unknownItemMessage}"
            fi
        fi
    done

    info "Parsed CSV: ${#selectedItems[@]} valid items selected"
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Parse Dialog Selections (from JSON output)
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function parseDialogSelections() {
    local output="$1"
    selectedItems=()

    if [[ ${#selectionDialogOptionRecords[@]} -gt 0 ]]; then
        local itemID=""

        for itemID in "${selectionDialogOptionRecords[@]}"; do
            if [[ -x /usr/bin/jq ]]; then
                if echo "${output}" | /usr/bin/jq -e --arg key "${itemID}" '.[$key] == true' >/dev/null 2>&1; then
                    selectedItems+=("${itemID}")
                fi
                continue
            fi

            if echo "${output}" | grep -Fq "\"${itemID}\":true" || echo "${output}" | grep -Fq "\"${itemID}\": true"; then
                selectedItems+=("${itemID}")
            fi
        done

        info "Parsed dialog selections: ${#selectedItems[@]} items selected"
        return 0
    fi

    # Get all possible item IDs
    local allIDs
    allIDs=($(getAllItemIDs))

    # Primary: fixed-string search for pattern like "itemID": true
    local itemID
    for itemID in "${allIDs[@]}"; do
        if echo "${output}" | grep -Fq "\"${itemID}\":true" || echo "${output}" | grep -Fq "\"${itemID}\": true"; then
            selectedItems+=("${itemID}")
        fi
    done

    # Fallback: JSON-aware jq parsing if grep found nothing
    if [[ ${#selectedItems[@]} -eq 0 ]] && [[ -x /usr/bin/jq ]]; then
        for itemID in "${allIDs[@]}"; do
            if echo "${output}" | /usr/bin/jq -e --arg key "${itemID}" '.[$key] == true' >/dev/null 2>&1; then
                selectedItems+=("${itemID}")
            fi
        done
    fi
    
    info "Parsed dialog selections: ${#selectedItems[@]} items selected"
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Show No Selectable Items Dialog
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function showNoSelectableItemsDialog() {
    requireLoggedInUser "display no selectable items dialog"

    local messageText="There are no selectable items available right now."

    if [[ ${selectionDialogTotalItemCount} -gt 0 ]] \
    && [[ "${selectionDialogStatusSublabelsEnabled:l}" == "true" ]] \
    && [[ ${selectionDialogDisabledItemCount} -eq ${selectionDialogTotalItemCount} ]]; then
        messageText="All available items are already installed, so there is nothing new to process right now."
    fi

    "${dialogBinary}" \
        --title "${selectionDialogTitle}" \
        --infotext "${scriptVersion}" \
        --messagefont "size=${fontSize}" \
        --message "${messageText}" \
        --icon "${mainDialogIcon}" \
        --button1text "Close" \
        --height 325 \
        --width 500 2>/dev/null

    notice "No selectable items were available in the interactive picker"
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Show Selection Dialog
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function showSelectionDialog() {
    if [[ "${operationMode}" == "silent" ]]; then
        parseOperationsCSV "${operationsCSV}"
        if [[ ${#selectedItems[@]} -eq 0 ]]; then
            warning "Valid item IDs for this run: $(getAllItemIDsCSV)"
            errorOut "Silent mode: no valid operations selected from operationsCSV"
            return 1
        fi
        return 0
    fi

    requireLoggedInUser "display selection dialog"

    selectionDialogAllowedItemIDs=()
    if ! operationsCSVIsEmpty "${operationsCSV}"; then
        parseOperationsCSV "${operationsCSV}"
        selectionDialogAllowedItemIDs=("${selectedItems[@]}")
        selectedItems=()

        if [[ ${#selectionDialogAllowedItemIDs[@]} -eq 0 ]]; then
            warning "Valid item IDs for this run: $(getAllItemIDsCSV)"
            warning "Interactive mode: no valid item IDs in operationsCSV; no items to display"
            showNoSelectableItemsDialog
            quitScript 0
        fi

        notice "Interactive mode: limiting selection dialog to ${#selectionDialogAllowedItemIDs[@]} item(s) from operationsCSV"
    fi

    local baseMessage
    local warningMessage=""
    local messageText
    local dialogOutput
    local rc

    # Build message (Parameter 7 replaces the built-in greeting verbatim)
    if [[ -n "${selectionDialogMessage}" ]]; then
        baseMessage="${selectionDialogMessage}"
    elif [[ "${homebrewItemsDeferred}" == "true" ]]; then
        baseMessage="**$(date +'Happy %A,') ${loggedInUserFirstname}!**\n\nSelect items to install; Homebrew casks and formulae install **after** Homebrew, which is added automatically."
    else
        baseMessage="**$(date +'Happy %A,') ${loggedInUserFirstname}!**\n\nSelect items to install; Homebrew casks and formulae are available **after** \`brew\` has been installed."
    fi

    # Build unified checkbox list (Installomator + Jamf, sorted together by display name)
    getSelectionDialogCheckboxesJSON

    if [[ ${selectionDialogTotalItemCount} -eq 0 ]]; then
        showNoSelectableItemsDialog
        quitScript 0
    fi

    if [[ ${#selectionDialogOptionRecords[@]} -eq 0 ]]; then
        showNoSelectableItemsDialog
        quitScript 0
    fi

    # Loop until at least one item is selected
    while true; do
        messageText="${baseMessage}"
        if [[ -n "${warningMessage}" ]]; then
            messageText="${messageText}\n\n**${warningMessage}**"
        fi

        dialogOutput="$("${dialogBinary}" \
            --title "${selectionDialogTitle}" \
            --infotext "${scriptVersion}" \
            --messagefont "size=${fontSize}" \
            --message "${messageText}" \
            --icon "${mainDialogIcon}" \
            --jsonstring "{\"checkbox\":${selectionDialogCheckboxesJSON}}" \
            --checkboxstyle "switch,large" \
            --json \
            --button1text "Continue" \
            --button2text "Cancel" \
            --height "${dialogHeight}" \
            --width 900 2>/dev/null)"

        rc=$?
        if [[ ${rc} -eq 2 ]]; then
            info "User cancelled selection dialog"
            quitScript 0
        elif [[ ${rc} -ne 0 ]]; then
            errorOut "Selection dialog exited unexpectedly (return code: ${rc})"
            quitScript "${rc}"
        fi

        parseDialogSelections "${dialogOutput}"
        if [[ ${#selectedItems[@]} -gt 0 ]]; then
            notice "User selected ${#selectedItems[@]} items"
            return 0
        fi

        # Warn and retry if no selections
        warning "No items selected in picker; re-showing selection dialog"
        warningMessage="**:red[Warning:]** Please select at least _one_ option before clicking **Continue**."
    done
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Separate Selected Items by Type
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function separateSelectedItemsByType() {
    selectedInstallomatorLabels=()
    selectedJamfPolicies=()
    selectedHomebrewItems=()
    
    for itemID in "${selectedItems[@]}"; do
        local itemType
        itemType=$(getItemType "${itemID}")
        
        if [[ "${itemType}" == "installomator" ]]; then
            selectedInstallomatorLabels+=("${itemID}")
        elif [[ "${itemType}" == "jamf" ]]; then
            selectedJamfPolicies+=("${itemID}")
        elif [[ "${itemType}" == "homebrew" ]]; then
            selectedHomebrewItems+=("${itemID}")
        fi
    done
    
    info "Separated selections: ${#selectedInstallomatorLabels[@]} Installomator, ${#selectedJamfPolicies[@]} Jamf policies, ${#selectedHomebrewItems[@]} Homebrew"
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Order Homebrew Label Before Homebrew Items
# Items run in selectedItems order (interactive: display-name order; silent: CSV order), so when Homebrew
# items are selected, move the Installomator `homebrew` label to the front, or add it when Homebrew is
# missing (deferred) and the label wasn't selected (or wasn't in the Parameter 5 allowlist).
# Jamf policy items move after the Homebrew items (keeping their relative order), because a policy may
# probe the user's login shell (e.g., one that expects Homebrew's gh and python3)
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function orderHomebrewLabelBeforeHomebrewItems() {
    local itemID=""
    local hasHomebrewItems="false"
    local -a jamfPolicyIDs=()
    local -a reorderedItems=()

    for itemID in "${selectedItems[@]}"; do
        if [[ "$(getItemType "${itemID}")" == "homebrew" ]]; then
            hasHomebrewItems="true"
            break
        fi
    done

    if [[ "${hasHomebrewItems}" != "true" ]]; then
        return 0
    fi

    for itemID in "${selectedItems[@]}"; do
        if [[ "$(getItemType "${itemID}")" == "jamf" ]]; then
            jamfPolicyIDs+=("${itemID}")
        fi
    done

    if (( ${#jamfPolicyIDs[@]} > 0 )); then
        reorderedItems=("${(@)selectedItems:|jamfPolicyIDs}" "${jamfPolicyIDs[@]}")
        if [[ "${reorderedItems[*]}" != "${selectedItems[*]}" ]]; then
            selectedItems=("${reorderedItems[@]}")
            info "Moved ${#jamfPolicyIDs[@]} Jamf policy item(s) after Homebrew items"
        fi
    fi

    if (( ${selectedItems[(Ie)homebrew]} > 0 )); then
        if [[ "${selectedItems[1]}" != "homebrew" ]]; then
            selectedItems=("homebrew" "${(@)selectedItems:#homebrew}")
            info "Moved Installomator 'homebrew' label to the front so Homebrew installs before Homebrew items"
        fi
        return 0
    fi

    if [[ "${homebrewItemsDeferred}" == "true" ]]; then
        selectedItems=("homebrew" "${selectedItems[@]}")
        notice "Homebrew is not installed; added Installomator 'homebrew' label ahead of selected Homebrew items"
    fi
}



####################################################################################################
#
# Execution Engine Functions
#
####################################################################################################

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Execute Installomator Label
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function executeInstallomatorLabel() {
    local label="$1"
    local validationPath="$2"
    local displayName="$3"
    local iconURL="$4"
    local installomatorExitCode
    local installomatorCheckPath=""
    local installomatorOwner=""
    local installomatorMode=""
    local subtitleSuffix=""

    # Check if already installed
    if [[ -n "${validationPath}" && -e "${validationPath}" ]]; then
        info "Skipping '${label}': ${validationPath} already exists"
        if [[ "${label}" == "homebrew" ]] && ! bootstrapHomebrewGitAfterLabel; then
            subtitleSuffix="; git is missing, so brew update is unavailable"
        fi
        if [[ "${label}" == "homebrew" && -n "${effectiveBrewPath}" ]]; then
            homebrewItemsDeferred="false"
        fi
        skippedItems+=("${displayName}")
        addCompletionReportRecord "${displayName}" "alreadyInstalled" "success" "${iconURL}" "No action was needed${subtitleSuffix}" "Already installed"
        return 0
    fi

    # Re-check ownership immediately before root executes Installomator (pre-flight check may be minutes old)
    if ! validateInstallomatorOwnership; then
        errorOut "Installomator path ${installomatorCheckPath} failed ownership re-check (${installomatorOwner}:${installomatorMode}); not running '${label}'"
        failedItems+=("${displayName}")
        addCompletionReportRecord "${displayName}" "notInstalled" "fail" "${iconURL}" "Please contact support if this app is required" "Not installed"
        return 1
    fi

    # Homebrew.pkg's postinstall needs git to leave a clean checkout, so Command Line Tools go first
    if [[ "${label}" == "homebrew" ]]; then
        bootstrapHomebrewGitBeforeLabel
    fi

    notice "Installing '${label}' (${displayName}) …"

    # Execute Installomator
    "${organizationInstallomatorFile}" "${label}" \
        DEBUG=0 NOTIFY=silent 2>&1 | while IFS= read -r installomatorOutputLine; do
            logComment "Installomator (${label}): ${installomatorOutputLine}"
        done
    installomatorExitCode=${pipestatus[1]}

    if [[ ${installomatorExitCode} -ne 0 ]]; then
        errorOut "Installomator failed for '${label}' (exit code: ${installomatorExitCode})"
        failedItems+=("${displayName}")
        addCompletionReportRecord "${displayName}" "notInstalled" "fail" "${iconURL}" "Please contact support if this app is required" "Not installed"
        return 1
    else
        info "Installomator completed for '${label}'"
        if [[ "${label}" == "homebrew" ]] && ! bootstrapHomebrewGitAfterLabel; then
            subtitleSuffix="; git is missing, so brew update is unavailable"
        fi
        # bootstrapHomebrewGitAfterLabel re-detects brew and pins the Homebrew user, so deferred Homebrew items can run now
        if [[ "${label}" == "homebrew" && -n "${effectiveBrewPath}" ]]; then
            homebrewItemsDeferred="false"
        fi
        completedItems+=("${displayName}")
        addCompletionReportRecord "${displayName}" "installed" "success" "${iconURL}" "Ready to use${subtitleSuffix}" "Installed"
        return 0
    fi
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Execute Jamf Policy
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function executeJamfPolicy() {
    local trigger="$1"
    local validationPath="$2"
    local displayName="$3"
    local iconURL="$4"
    local jamfExitCode
    
    # Check if already configured (validation path exists)
    if [[ -n "${validationPath}" && -e "${validationPath}" ]]; then
        info "Skipping policy '${trigger}': ${validationPath} already exists"
        skippedItems+=("${displayName}")
        addCompletionReportRecord "${displayName}" "alreadyInstalled" "success" "${iconURL}" "No action was needed" "Already installed"
        return 0
    fi
    
    notice "Executing Jamf policy '${trigger}' (${displayName}) …"
    
    # Execute Jamf policy and log output
    "${jamfBinary}" policy -event "${trigger}" 2>&1 | while IFS= read -r jamfOutputLine; do
        logComment "Jamf (${trigger}): ${jamfOutputLine}"
    done
    jamfExitCode=${pipestatus[1]}

    # Post-execution validation
    if [[ ${jamfExitCode} -eq 0 ]]; then
        if [[ -n "${validationPath}" && -e "${validationPath}" ]]; then
            info "Jamf policy '${trigger}' completed successfully and validated"
            completedItems+=("${displayName}")
            addCompletionReportRecord "${displayName}" "installed" "success" "${iconURL}" "Ready to use" "Installed"
            return 0
        else
            warning "Jamf policy '${trigger}' completed but validation path not found: ${validationPath}"
            # Still mark as completed since jamf returned 0
            completedItems+=("${displayName}")
            addCompletionReportRecord "${displayName}" "needsReview" "error" "${iconURL}" "Installed, but we could not fully confirm the result" "Needs review"
            return 0
        fi
    else
        errorOut "Jamf policy '${trigger}' failed (exit code: ${jamfExitCode})"
        failedItems+=("${displayName}")
        addCompletionReportRecord "${displayName}" "notInstalled" "fail" "${iconURL}" "Please contact support if this app is required" "Not installed"
        return 1
    fi
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Update Homebrew Metadata (Optional)
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function updateHomebrewMetadataIfNeeded() {
    local homebrewUpdateExitCode=0

    if [[ "${homebrewUpdateBeforeInstall:l}" != "true" ]]; then
        return 0
    fi

    if [[ "${homebrewUpdateAttempted}" == "true" ]]; then
        [[ "${homebrewUpdateSucceeded}" == "false" ]] && return 1
        return 0
    fi

    homebrewUpdateAttempted="true"

    # `brew update` needs git; skip it instead of failing every Homebrew item (bottle and cask installs still work)
    if ! resolveHomebrewGitPath; then
        warning "git not found; skipping brew update (Homebrew metadata may be stale)"
        homebrewUpdateSucceeded="skipped"
        return 0
    fi

    if ! refreshHomebrewExecutionUser; then
        errorOut "The Homebrew user for this run is not logged in; cannot update Homebrew metadata"
        homebrewUpdateSucceeded="false"
        return 1
    fi

    setHomebrewCommandEnvironment

    notice "Updating Homebrew metadata as ${loggedInUser} …"
    runAsUser "${loggedInUser}" "${homebrewCommandEnvironment[@]}" \
        "${effectiveBrewPath}" update 2>&1 | while IFS= read -r homebrewOutputLine; do
        logComment "Homebrew (update): ${homebrewOutputLine}"
    done
    homebrewUpdateExitCode=${pipestatus[1]}

    if [[ ${homebrewUpdateExitCode} -ne 0 ]]; then
        errorOut "Homebrew update failed (exit code: ${homebrewUpdateExitCode})"
        homebrewUpdateSucceeded="false"
        return 1
    fi

    info "Homebrew metadata update completed"
    homebrewUpdateSucceeded="true"
    return 0
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Ensure Homebrew Completion Directories
# Brew's completion child process can write into existing directories under share/ but can't create them
# (EPERM), so create them once per run as the Homebrew user (never root)
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function ensureHomebrewCompletionDirectories() {
    local brewPrefix="${effectiveBrewPath:h:h}"
    local zshCompletionDirectory="${brewPrefix}/share/zsh/site-functions"
    local fishCompletionDirectory="${brewPrefix}/share/fish/vendor_completions.d"
    local mkdirExitCode=0

    if [[ "${homebrewCreateCompletionDirectories:l}" != "true" ]]; then
        return 0
    fi

    if [[ "${homebrewCompletionDirectoriesAttempted}" == "true" ]]; then
        return 0
    fi

    homebrewCompletionDirectoriesAttempted="true"

    if [[ -d "${zshCompletionDirectory}" && -d "${fishCompletionDirectory}" ]]; then
        return 0
    fi

    info "Creating Homebrew completion directories under ${brewPrefix}/share as ${loggedInUser} …"
    runAsUser "${loggedInUser}" /bin/mkdir -p "${zshCompletionDirectory}" "${fishCompletionDirectory}" 2>&1 | while IFS= read -r mkdirOutputLine; do
        logComment "Homebrew (completions): ${mkdirOutputLine}"
    done
    mkdirExitCode=${pipestatus[1]}

    if [[ ${mkdirExitCode} -ne 0 ]]; then
        warning "Could not create Homebrew completion directories under ${brewPrefix}/share (exit code: ${mkdirExitCode}); shell completions may be missing"
        return 1
    fi

    return 0
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Install Command Line Tools (Optional)
# Supplies git for Homebrew and the user's shell when none is found; runs as root via softwareupdate,
# so no logged-in user, admin rights, or prompts are needed. Once per run; never aborts the run.
# Adapted from Rich Trouton's install_xcode_command_line_tools.sh (macOS 10.15+ branch only)
# https://github.com/rtrouton/rtrouton_scripts/tree/main/rtrouton_scripts/install_xcode_command_line_tools
# Returns: 0 if git is available (or the setting is disabled), 1 otherwise
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function installCommandLineTools() {
    local softwareUpdateList=""
    local commandLineToolsLabel=""
    local softwareUpdateExitCode=0
    local stepStartSeconds=0

    if [[ "${homebrewAutoInstallCommandLineTools:l}" != "true" ]]; then
        return 0
    fi

    if resolveHomebrewGitPath; then
        return 0
    fi

    if [[ "${commandLineToolsAttempted}" == "true" ]]; then
        return 1
    fi

    commandLineToolsAttempted="true"

    notice "git not found; installing Command Line Tools …"

    # The trigger file makes softwareupdate list Command Line Tools. /tmp is world-writable, so never follow
    # an existing (possibly user-planted) path as root: remove it, create exclusively, then verify
    rm -f -- "${commandLineToolsTriggerFile}" 2>/dev/null
    if ! ( setopt NO_CLOBBER; : > "${commandLineToolsTriggerFile}" ) 2>/dev/null; then
        warning "Could not create ${commandLineToolsTriggerFile}; skipping Command Line Tools install"
        return 1
    fi
    commandLineToolsTriggerFileCreated="true"

    if [[ -L "${commandLineToolsTriggerFile}" || ! -f "${commandLineToolsTriggerFile}" || ! -O "${commandLineToolsTriggerFile}" ]]; then
        warning "${commandLineToolsTriggerFile} is not a root-owned regular file; skipping Command Line Tools install"
        commandLineToolsTriggerFileCreated="false"
        return 1
    fi

    # Stream scan output to the log as it arrives (the scan can be quiet for a minute or more) and keep it for parsing
    info "Checking softwareupdate for Command Line Tools (this can take a minute or more) …"
    stepStartSeconds=${SECONDS}
    /usr/sbin/softwareupdate --list 2>&1 | while IFS= read -r softwareUpdateOutputLine; do
        softwareUpdateList+="${softwareUpdateOutputLine}"$'\n'
        [[ -n "${softwareUpdateOutputLine//[[:space:]]/}" ]] && logComment "softwareupdate (CLT scan): ${softwareUpdateOutputLine}"
    done
    info "softwareupdate scan finished in $(( SECONDS - stepStartSeconds )) seconds"

    # Newest non-beta label; version-aware sort so 26.10 ranks above 26.9
    commandLineToolsLabel="$( print -r -- "${softwareUpdateList}" \
        | /usr/bin/grep -E '^[[:space:]]*\* Label: Command Line Tools' \
        | /usr/bin/grep -vi 'beta' \
        | /usr/bin/sed -E 's/^[[:space:]]*\* Label: //; s/[[:space:]]+$//' \
        | /usr/bin/sort -V \
        | /usr/bin/tail -n 1 )"

    if [[ -z "${commandLineToolsLabel}" ]]; then
        rm -f -- "${commandLineToolsTriggerFile}" 2>/dev/null
        commandLineToolsTriggerFileCreated="false"
        warning "No Command Line Tools found in softwareupdate (offline, blocked Apple CDN, or deferred updates); Homebrew stays without git"
        return 1
    fi

    notice "Installing '${commandLineToolsLabel}' via softwareupdate (large download; this can take several minutes) …"
    stepStartSeconds=${SECONDS}
    /usr/sbin/softwareupdate --install "${commandLineToolsLabel}" --verbose 2>&1 | /usr/bin/tr '\r' '\n' | while IFS= read -r softwareUpdateOutputLine; do
        [[ -n "${softwareUpdateOutputLine//[[:space:]]/}" ]] && logComment "softwareupdate (CLT): ${softwareUpdateOutputLine}"
    done
    softwareUpdateExitCode=${pipestatus[1]}

    rm -f -- "${commandLineToolsTriggerFile}" 2>/dev/null
    commandLineToolsTriggerFileCreated="false"

    if [[ ${softwareUpdateExitCode} -ne 0 ]]; then
        warning "softwareupdate failed to install '${commandLineToolsLabel}' after $(( SECONDS - stepStartSeconds )) seconds (exit code: ${softwareUpdateExitCode}); Homebrew stays without git"
        return 1
    fi

    info "softwareupdate finished installing '${commandLineToolsLabel}' in $(( SECONDS - stepStartSeconds )) seconds"

    if ! /usr/bin/xcode-select -print-path >/dev/null 2>&1; then
        info "Selecting /Library/Developer/CommandLineTools as the active developer directory"
        /usr/bin/xcode-select --switch /Library/Developer/CommandLineTools 2>&1 | while IFS= read -r xcodeSelectOutputLine; do
            logComment "xcode-select: ${xcodeSelectOutputLine}"
        done
    fi

    if ! resolveHomebrewGitPath; then
        warning "softwareupdate installed '${commandLineToolsLabel}', but git was not found; Homebrew stays without git"
        return 1
    fi

    info "Command Line Tools installed; git at ${homebrewGitPath}"
    logHomebrewVersion
    return 0
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Log Homebrew Version
# Once per run, when brew exists and the pinned Homebrew user is still logged in (brew refuses root).
# `-dirty` means tracked files in the Homebrew checkout differ from HEAD; Homebrew.pkg's postinstall
# resets its checkout only when Command Line Tools `git` is already installed
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function logHomebrewVersion() {
    local homebrewVersion=""

    if [[ "${homebrewVersionLogged}" == "true" ]]; then
        return 0
    fi

    if [[ -z "${effectiveBrewPath}" || ! -x "${effectiveBrewPath}" || -z "${homebrewExecutionUser}" ]]; then
        return 0
    fi

    if ! refreshHomebrewExecutionUser; then
        return 0
    fi

    homebrewVersionLogged="true"
    setHomebrewCommandEnvironment
    homebrewVersion="$( runAsUser "${loggedInUser}" "${homebrewCommandEnvironment[@]}" "${effectiveBrewPath}" --version 2>/dev/null | /usr/bin/head -n 1 )"

    if [[ "${homebrewVersion}" == *-dirty ]]; then
        warning "${homebrewVersion}: Homebrew checkout has local changes (likely installed before git was available); as ${loggedInUser}, run 'brew update-reset'"
    elif [[ -n "${homebrewVersion}" ]]; then
        info "${homebrewVersion}"
    fi

    return 0
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Bootstrap git Before Installomator `homebrew` Label
# Homebrew.pkg's postinstall resets its git checkout (`reset --hard`, `clean -f -d`) only when
# `xcode-select -print-path` has `git`; without it, brew reports `-dirty`. Install Command Line Tools first.
# Brew is not installed yet, so no Homebrew user is needed
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function bootstrapHomebrewGitBeforeLabel() {
    if [[ "${enableHomebrewItems:l}" != "true" ]]; then
        return 0
    fi

    installCommandLineTools
    markCommandLineToolsInspectItemComplete
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Bootstrap git After Installomator `homebrew` Label
# Runs after the label installs or skips Homebrew, so an existing Homebrew without git gets it too
# (Command Line Tools alone don't clean an already-dirty checkout); logs `brew --version`
# Returns: 0 if git is available (or Homebrew items are disabled or brew is missing), 1 if git is still missing
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function bootstrapHomebrewGitAfterLabel() {
    local previousLoggedInUser="${loggedInUser}"

    if [[ "${enableHomebrewItems:l}" != "true" ]]; then
        return 0
    fi

    # Pre-flight leaves effectiveBrewPath empty when Homebrew was missing (or no Homebrew items are configured)
    if [[ -z "${effectiveBrewPath}" ]]; then
        effectiveBrewPath="$(detectHomebrewBinary)"
    fi

    if [[ -z "${effectiveBrewPath}" ]]; then
        return 0
    fi

    # Pin the Homebrew user if pre-flight couldn't; Command Line Tools install itself needs no user
    if [[ -z "${homebrewExecutionUser}" ]]; then
        if refreshHomebrewExecutionUser; then
            homebrewExecutionUser="${loggedInUser}"
        else
            loggedInUser="${previousLoggedInUser}"
        fi
    fi

    installCommandLineTools
    markCommandLineToolsInspectItemComplete
    logHomebrewVersion

    if ! resolveHomebrewGitPath; then
        if [[ "${homebrewAutoInstallCommandLineTools:l}" != "true" ]]; then
            warning "git not found; brew update and third-party taps are unavailable (homebrewAutoInstallCommandLineTools=false)"
        fi
        return 1
    fi

    return 0
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Trust Homebrew Item (Optional)
# Input: Homebrew item ID, brew mode (cask|formula), brew token
# Only fully-qualified third-party tokens (`user/tap/name`) need trust; official taps are always trusted
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function trustHomebrewItemIfNeeded() {
    local homebrewID="$1"
    local brewMode="$2"
    local brewToken="$3"
    local homebrewTrustExitCode=0

    if [[ "${homebrewAutoTrustItems:l}" != "true" ]]; then
        return 0
    fi

    if [[ ! "${brewToken}" =~ ^[^/]+/[^/]+/[^/]+$ || "${brewToken:l}" == homebrew/* ]]; then
        return 0
    fi

    setHomebrewCommandEnvironment

    info "Trusting Homebrew ${brewMode} '${brewToken}' for ${loggedInUser} …"
    runAsUser "${loggedInUser}" "${homebrewCommandEnvironment[@]}" \
        "${effectiveBrewPath}" trust "--${brewMode}" "${brewToken}" 2>&1 | while IFS= read -r homebrewOutputLine; do
        logComment "Homebrew (trust:${homebrewID}): ${homebrewOutputLine}"
    done
    homebrewTrustExitCode=${pipestatus[1]}

    if [[ ${homebrewTrustExitCode} -ne 0 ]]; then
        warning "Homebrew trust failed for '${homebrewID}' (exit code: ${homebrewTrustExitCode}); attempting install anyway"
        return 1
    fi

    return 0
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Remove Homebrew Cask CLI Quarantine
# Input: Homebrew item ID, resolved validation path (non-`.app` cask)
# Removes quarantine from the real file (symlinks resolved) as the logged-in user only when it is a
# Mach-O signed with Developer ID Application and hardened runtime (`spctl` can't assess bare Mach-O)
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function removeHomebrewCLIQuarantineIfNeeded() {
    local homebrewID="$1"
    local targetPath="$2"
    local realPath=""
    local fileType=""
    local codesignVerification=""
    local codesignExitCode=0
    local codesignDetails=""
    local quarantineExitCode=0

    if [[ "${homebrewAutoRemoveQuarantineCLI:l}" != "true" ]]; then
        return 0
    fi

    realPath="${targetPath:A}"

    if [[ ! -f "${realPath}" ]]; then
        warning "Not removing quarantine for '${homebrewID}': ${realPath} is not a regular file; quarantine kept"
        return 1
    fi

    if ! /usr/bin/xattr -p com.apple.quarantine "${realPath}" >/dev/null 2>&1; then
        info "No quarantine flag on ${realPath}"
        return 0
    fi

    fileType="$( /usr/bin/file -b "${realPath}" 2>&1 )"

    if [[ "${fileType}" != *Mach-O* ]]; then
        warning "Not removing quarantine for '${homebrewID}': ${realPath} is not a Mach-O binary (${fileType}); quarantine kept"
        return 1
    fi

    codesignVerification="$( /usr/bin/codesign --verify --strict --verbose=2 -R='anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists' "${realPath}" 2>&1 )"
    codesignExitCode=$?

    if [[ ${codesignExitCode} -ne 0 ]]; then
        warning "Code signature check failed for '${homebrewID}' (${realPath}); quarantine kept: ${codesignVerification//$'\n'/ }"
        return 1
    fi

    codesignDetails="$( /usr/bin/codesign -dv --verbose=2 "${realPath}" 2>&1 )"

    if ! print -r -- "${codesignDetails}" | /usr/bin/grep -Eq '^Authority=Developer ID Application: '; then
        warning "Not removing quarantine for '${homebrewID}': ${realPath} is not signed with a Developer ID Application certificate; quarantine kept"
        return 1
    fi

    if ! print -r -- "${codesignDetails}" | /usr/bin/grep -Eq '^CodeDirectory .*flags=0x[0-9a-fA-F]+\([^)]*runtime[^)]*\)'; then
        warning "Not removing quarantine for '${homebrewID}': ${realPath} hardened runtime not enabled; quarantine kept"
        return 1
    fi

    info "Developer ID + hardened runtime verified for '${homebrewID}' (${realPath})"

    runAsUser "${loggedInUser}" /usr/bin/xattr -d com.apple.quarantine "${realPath}" 2>&1 | while IFS= read -r quarantineOutputLine; do
        logComment "Homebrew (quarantine:${homebrewID}): ${quarantineOutputLine}"
    done
    quarantineExitCode=${pipestatus[1]}

    if [[ ${quarantineExitCode} -ne 0 ]]; then
        warning "Quarantine removal failed for '${homebrewID}' (exit code: ${quarantineExitCode})"
        return 1
    fi

    info "Removed quarantine flag from ${realPath}"
    return 0
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Remove Homebrew Quarantine (Optional)
# Input: Homebrew item ID, brew mode (cask|formula), resolved validation path
# Only cask `.app` bundles; quarantine is removed as the logged-in user only after Gatekeeper accepts the app
# Non-`.app` casks (command-line binaries) go to removeHomebrewCLIQuarantineIfNeeded()
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function removeHomebrewQuarantineIfNeeded() {
    local homebrewID="$1"
    local brewMode="$2"
    local targetPath="$3"
    local gatekeeperAssessment=""
    local gatekeeperExitCode=0
    local quarantineExitCode=0

    if [[ "${brewMode}" == "cask" && "${targetPath}" != *.app ]]; then
        removeHomebrewCLIQuarantineIfNeeded "${homebrewID}" "${targetPath}"
        return $?
    fi

    if [[ "${homebrewAutoRemoveQuarantine:l}" != "true" ]]; then
        return 0
    fi

    if [[ "${brewMode}" != "cask" || "${targetPath}" != *.app ]]; then
        return 0
    fi

    if [[ -L "${targetPath}" || ! -d "${targetPath}" ]]; then
        warning "Not removing quarantine for '${homebrewID}': ${targetPath} is not an app bundle directory"
        return 1
    fi

    if ! /usr/bin/xattr -p com.apple.quarantine "${targetPath}" >/dev/null 2>&1; then
        info "No quarantine flag on ${targetPath}"
        return 0
    fi

    gatekeeperAssessment="$( /usr/sbin/spctl --assess --type execute --verbose=2 "${targetPath}" 2>&1 )"
    gatekeeperExitCode=$?

    if [[ ${gatekeeperExitCode} -ne 0 ]]; then
        warning "Gatekeeper rejected '${homebrewID}' (${targetPath}); quarantine kept: ${gatekeeperAssessment//$'\n'/ }"
        return 1
    fi

    info "Gatekeeper accepted '${homebrewID}': ${gatekeeperAssessment//$'\n'/ }"

    runAsUser "${loggedInUser}" /usr/bin/xattr -drs com.apple.quarantine "${targetPath}" 2>&1 | while IFS= read -r quarantineOutputLine; do
        logComment "Homebrew (quarantine:${homebrewID}): ${quarantineOutputLine}"
    done
    quarantineExitCode=${pipestatus[1]}

    if [[ ${quarantineExitCode} -ne 0 ]]; then
        warning "Quarantine removal failed for '${homebrewID}' (exit code: ${quarantineExitCode})"
        return 1
    fi

    info "Removed quarantine flag from ${targetPath}"
    return 0
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Execute Homebrew Item
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function executeHomebrewItem() {
    local homebrewID="$1"
    local brewMode="$2"
    local brewToken="$3"
    local validationPath="$4"
    local displayName="$5"
    local iconURL="$6"
    local homebrewExitCode=0
    local homebrewSudoBlocked="false"
    local homebrewWarningDetected="false"
    local homebrewWarningDetail=""
    local userApplicationsDirectory=""
    local -a brewCommand=()

    if [[ -n "${validationPath}" && -e "${validationPath}" ]]; then
        info "Skipping Homebrew item '${homebrewID}': ${validationPath} already exists"
        skippedItems+=("${displayName}")
        addCompletionReportRecord "${displayName}" "alreadyInstalled" "success" "${iconURL}" "No action was needed" "Already installed"
        return 0
    fi

    if [[ -z "${effectiveBrewPath}" || ! -x "${effectiveBrewPath}" ]]; then
        errorOut "Homebrew item '${homebrewID}' cannot run because no working brew binary is available"
        failedItems+=("${displayName}")
        addCompletionReportRecord "${displayName}" "notInstalled" "fail" "${iconURL}" "Homebrew is not installed or not executable" "Not installed"
        return 1
    fi

    if ! refreshHomebrewExecutionUser; then
        errorOut "Homebrew item '${homebrewID}' cannot run because the Homebrew user for this run is not logged in"
        failedItems+=("${displayName}")
        addCompletionReportRecord "${displayName}" "notInstalled" "fail" "${iconURL}" "The same user must stay logged in for Homebrew installs" "Not installed"
        return 1
    fi

    installCommandLineTools
    markCommandLineToolsInspectItemComplete

    if ! updateHomebrewMetadataIfNeeded; then
        failedItems+=("${displayName}")
        addCompletionReportRecord "${displayName}" "notInstalled" "fail" "${iconURL}" "Homebrew metadata update failed" "Not installed"
        return 1
    fi

    ensureHomebrewCompletionDirectories

    trustHomebrewItemIfNeeded "${homebrewID}" "${brewMode}" "${brewToken}"

    setHomebrewCommandEnvironment
    brewCommand=(
        "${homebrewCommandEnvironment[@]}"
        HOMEBREW_NO_AUTO_UPDATE=1
        "${effectiveBrewPath}"
        install
    )

    if [[ "${brewMode}" == "cask" ]]; then
        brewCommand+=(--cask)

        # Non-admin users can't write to /Applications; install apps to ~/Applications instead of prompting for sudo
        if [[ "${loggedInUserIsAdmin}" == "false" ]]; then
            userApplicationsDirectory="${loggedInUserHomeDirectory}/Applications"
            runAsUser "${loggedInUser}" /bin/mkdir -p "${userApplicationsDirectory}"
            brewCommand+=("--appdir=${userApplicationsDirectory}")
            info "${loggedInUser} is not an administrator; installing '${brewToken}' to ${userApplicationsDirectory}"
        fi
    fi

    brewCommand+=("${brewToken}")

    notice "Installing Homebrew ${brewMode} '${brewToken}' (${displayName}) as ${loggedInUser} …"

    runAsUser "${loggedInUser}" "${brewCommand[@]}" 2>&1 | while IFS= read -r homebrewOutputLine; do
        logComment "Homebrew (${homebrewID}): ${homebrewOutputLine}"
        [[ "${homebrewOutputLine}" == *HOMEBREW_NO_SUDO* ]] && homebrewSudoBlocked="true"

        # Brew can exit 0 after a child process fails (e.g., shell completions under ${homebrewPrefix}/share)
        case "${homebrewOutputLine}" in
            *"Operation not permitted"*|*"Permission denied"*)
                homebrewWarningDetected="true"
                if [[ -z "${homebrewWarningDetail}" ]]; then
                    homebrewWarningDetail="${homebrewOutputLine#"${homebrewOutputLine%%[^[:space:]]*}"}"
                fi
                ;;
            *"An exception occurred within a child process"*)
                homebrewWarningDetected="true"
                ;;
        esac
    done
    homebrewExitCode=${pipestatus[1]}

    if [[ ${homebrewExitCode} -ne 0 ]]; then
        failedItems+=("${displayName}")
        if [[ "${homebrewSudoBlocked}" == "true" ]]; then
            errorOut "Homebrew install failed for '${homebrewID}' (exit code: ${homebrewExitCode}); package requires administrator privileges"
            addCompletionReportRecord "${displayName}" "notInstalled" "fail" "${iconURL}" "Requires administrator rights; please contact support" "Not installed"
        else
            errorOut "Homebrew install failed for '${homebrewID}' (exit code: ${homebrewExitCode})"
            addCompletionReportRecord "${displayName}" "notInstalled" "fail" "${iconURL}" "Please contact support if this package is required" "Not installed"
        fi
        return 1
    fi

    if [[ "${homebrewWarningDetected}" == "true" ]]; then
        warning "Homebrew reported errors for '${homebrewID}' despite exit code 0; shell completions or other extras may be missing${homebrewWarningDetail:+: ${homebrewWarningDetail}}"
    fi

    if [[ -n "${validationPath}" && -e "${validationPath}" ]]; then
        info "Homebrew install completed for '${homebrewID}' and validated"
        removeHomebrewQuarantineIfNeeded "${homebrewID}" "${brewMode}" "${validationPath}"
        completedItems+=("${displayName}")
        if [[ "${homebrewWarningDetected}" == "true" ]]; then
            addCompletionReportRecord "${displayName}" "installed" "success" "${iconURL}" "Ready to use; Homebrew reported warnings" "Installed"
        else
            addCompletionReportRecord "${displayName}" "installed" "success" "${iconURL}" "Ready to use" "Installed"
        fi
        return 0
    fi

    warning "Homebrew install '${homebrewID}' completed but validation path not found: ${validationPath}"
    completedItems+=("${displayName}")
    addCompletionReportRecord "${displayName}" "needsReview" "error" "${iconURL}" "Installed, but we could not fully confirm the result" "Needs review"
    return 0
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Ensure Homebrew Shell Environment (Optional; Apple silicon only)
# Homebrew.pkg's /etc/paths.d/homebrew lands after /etc/paths, so /opt/homebrew/bin follows /usr/bin and
# `python3` resolves to /usr/bin/python3; append `brew shellenv` to the logged-in user's ~/.zprofile.
# Reads and writes as the user (never root), so no root write follows a user-controlled symlink.
# Intel needs nothing: /usr/local/bin already precedes /usr/bin. Logs only; never fails the run
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function ensureHomebrewShellEnvironment() {
    local brewPrefix="${effectiveBrewPath:h:h}"
    local userShell=""
    local zprofilePath=""
    local shellEnvironmentLine=""
    local shellEnvironmentBlock=""
    local appendExitCode=0

    if [[ "${homebrewAddShellEnvironmentToZprofile:l}" != "true" ]]; then
        return 0
    fi

    if [[ -z "${effectiveBrewPath}" ]]; then
        return 0
    fi

    if [[ "${brewPrefix}" == "/usr/local" ]]; then
        return 0
    fi

    if ! refreshHomebrewExecutionUser; then
        warning "The Homebrew user for this run is not logged in; not adding Homebrew to ~/.zprofile"
        return 0
    fi

    if [[ -z "${loggedInUserHomeDirectory}" ]]; then
        warning "Home directory for ${loggedInUser} is unknown; not adding Homebrew to ~/.zprofile"
        return 0
    fi

    shellEnvironmentLine="eval \"\$(${effectiveBrewPath} shellenv)\""
    zprofilePath="${loggedInUserHomeDirectory}/.zprofile"

    userShell=$( /usr/bin/dscl -plist . read "/Users/${loggedInUser}" UserShell 2>/dev/null | /usr/bin/plutil -extract "dsAttrTypeStandard:UserShell.0" raw -o - - 2>/dev/null )
    if [[ "${userShell}" != */zsh ]]; then
        warning "${loggedInUser}'s login shell is ${userShell:-unknown}, not zsh; not editing ~/.zprofile. To put Homebrew ahead of /usr/bin, add this line to that shell's login file: ${shellEnvironmentLine}"
        return 0
    fi

    if runAsUser "${loggedInUser}" /usr/bin/grep -qsF -e "brew shellenv" -e "${effectiveBrewPath:h}" "${zprofilePath}"; then
        info "${zprofilePath} already sets up Homebrew; leaving it unchanged"
        return 0
    fi

    shellEnvironmentBlock=$'\n'"# Added by SYM-Lite: put Homebrew ahead of /usr/bin"$'\n'"${shellEnvironmentLine}"

    info "Adding Homebrew shell environment to ${zprofilePath} as ${loggedInUser} …"
    runAsUser "${loggedInUser}" /bin/sh -c 'printf "%s\n" "$1" >> "$2"' sh "${shellEnvironmentBlock}" "${zprofilePath}" 2>&1 | while IFS= read -r zprofileOutputLine; do
        logComment "Homebrew (zprofile): ${zprofileOutputLine}"
    done
    appendExitCode=${pipestatus[1]}

    if [[ ${appendExitCode} -ne 0 ]]; then
        warning "Could not update ${zprofilePath} (exit code: ${appendExitCode}); to put Homebrew ahead of /usr/bin, ${loggedInUser} can add: ${shellEnvironmentLine}"
        return 0
    fi

    info "Added '${shellEnvironmentLine}' to ${zprofilePath}; new Terminal sessions put Homebrew ahead of /usr/bin"
    return 0
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Log python3 Resolution
# Logs which `python3` the logged-in user's zsh login shell resolves (it reads ~/.zprofile, so this also
# confirms ensureHomebrewShellEnvironment). Never executes /usr/bin/python3: without Command Line Tools,
# its stub prompts the user to install them. Warns only when Homebrew `python3` is expected (`formula:python3`
# selected or brewed `python3` present); otherwise the info line is enough. Logs only; never fails the run
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function logPython3Resolution() {
    local python3Path=""
    local python3VersionOutput=""
    local python3Version=""
    local python3Expected="false"
    local python3Issue=""

    if ! refreshHomebrewExecutionUser; then
        return 0
    fi

    if (( ${selectedHomebrewItems[(Ie)formula:python3]} > 0 )); then
        python3Expected="true"
    elif [[ -n "${effectiveBrewPath}" && -x "${effectiveBrewPath:h}/python3" ]]; then
        python3Expected="true"
    fi

    setHomebrewCommandEnvironment
    python3Path="$( runAsUser "${loggedInUser}" "${homebrewCommandEnvironment[@]}" /bin/zsh -lc 'command -v python3' </dev/null 2>/dev/null | /usr/bin/head -n 1 )"

    if [[ -z "${python3Path}" ]]; then
        info "python3 for ${loggedInUser}'s login shell: not found"
        python3Issue="python3 is missing from ${loggedInUser}'s login shell"
    elif [[ "${python3Path}" == "/usr/bin/python3" ]]; then
        info "python3 for ${loggedInUser}'s login shell: ${python3Path} (macOS system python3; not executed)"
        python3Issue="python3 for ${loggedInUser} resolves to /usr/bin/python3, not Homebrew's; check that ~/.zprofile runs brew shellenv"
    elif [[ "${python3Path}" != /* ]]; then
        info "python3 for ${loggedInUser}'s login shell: ${python3Path} (not a file path; not executed)"
    else
        python3VersionOutput="$( runAsUser "${loggedInUser}" "${homebrewCommandEnvironment[@]}" "${python3Path}" --version </dev/null 2>&1 | /usr/bin/head -n 1 )"
        info "python3 for ${loggedInUser}'s login shell: ${python3Path} (${python3VersionOutput:-unknown version})"
        python3Version="${python3VersionOutput#Python }"
        if [[ ! "${python3Version}" =~ ^[0-9]+\.[0-9]+ ]] || ! is-at-least 3.10 "${python3Version}"; then
            python3Issue="python3 at ${python3Path} is not 3.10 or newer (${python3VersionOutput:-unknown version})"
        fi
    fi

    if [[ -n "${python3Issue}" && "${python3Expected}" == "true" ]]; then
        warning "${python3Issue}"
    fi

    return 0
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Unified Execution Dispatcher
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function executeSYMLiteItems() {
    notice "Starting execution of ${#selectedItems[@]} selected items"
    completionReportRecords=()

    if [[ ${#selectedItems[@]} -eq 0 ]]; then
        errorOut "No selected items available for execution"
        return 1
    fi
    
    if [[ "${operationMode}" != "silent" ]]; then
        requireLoggedInUser "launch Inspect Mode"

        # Create Inspect Mode configuration
        notice "Creating Inspect Mode configuration …"
        if ! createSYMLiteInspectConfig; then
            fatal "Failed to create Inspect Mode configuration"
        fi

        prepareInspectConfigForUser

        # Launch Dialog in background for real-time progress
        notice "Launching Inspect Mode dialog …"
        createDialogCommandFile
        if ! launchAsUserInBackground "${loggedInUser}" /usr/bin/env DIALOG_INSPECT_CONFIG="${dialogInspectModeJSONFile}" "${dialogBinary}" --commandfile "${dialogCommandFile}" --inspect-mode; then
            fatal "Failed to launch Inspect Mode dialog"
        fi
        info "Inspect Mode PID: ${dialogPID}"

        # Give dialog a moment to launch
        sleep 2
    else
        info "Silent mode enabled; skipping Inspect Mode UI"
    fi
    
    local homebrewShellEnvironmentEnsured="false"

    # Process each selected item sequentially
    for itemID in "${selectedItems[@]}"; do
        local itemType
        itemType=$(getItemType "${itemID}")

        local itemConfig
        itemConfig=$(getItemConfig "${itemID}")

        if [[ "${itemType}" == "installomator" ]]; then
            parseInstallomatorItem "${itemConfig}"
            executeInstallomatorLabel "${itemLabel}" "${itemValidationPath}" "${itemDisplayName}" "${itemIconURL}"
        elif [[ "${itemType}" == "jamf" ]]; then
            # Jamf policies run after Homebrew items; put Homebrew ahead of /usr/bin before the first one
            if (( ${#selectedHomebrewItems[@]} > 0 )) && [[ "${homebrewShellEnvironmentEnsured}" != "true" ]]; then
                ensureHomebrewShellEnvironment
                homebrewShellEnvironmentEnsured="true"
            fi
            parseJamfPolicyItem "${itemConfig}"
            executeJamfPolicy "${itemTrigger}" "${itemValidationPath}" "${itemDisplayName}" "${itemIconURL}"
        elif [[ "${itemType}" == "homebrew" ]]; then
            parseHomebrewItem "${itemConfig}"
            executeHomebrewItem "${itemHomebrewID}" "${itemBrewMode}" "${itemBrewToken}" "${itemValidationPath}" "${itemDisplayName}" "${itemIconURL}"
        else
            warning "Unknown item type for ID: ${itemID}"
        fi
    done

    # Put Homebrew ahead of /usr/bin in the user's login shell (Apple silicon), then log which python3 it resolves
    if (( ${#selectedHomebrewItems[@]} > 0 )); then
        if [[ "${homebrewShellEnvironmentEnsured}" != "true" ]]; then
            ensureHomebrewShellEnvironment
        fi
        logPython3Resolution
    fi

    if [[ -n "${dialogPID}" ]]; then
        # Wait for Dialog to close (with timeout)
        info "Waiting for Inspect Mode (PID: ${dialogPID}) to close …"
        local waitCount=0
        local maxWait=30
        while kill -0 "${dialogPID}" 2>/dev/null && (( waitCount < maxWait )); do
            sleep 1
            ((waitCount++))
        done

        if kill -0 "${dialogPID}" 2>/dev/null; then
            info "Dialog did not close after ${maxWait} seconds; requesting quit"
            closeInspectMode "timeout waiting for Continue"
        fi

        dialogPID=""
        removeDialogCommandFile
        info "Inspect Mode closed."
    fi
    
    notice "Execution complete: ${#completedItems[@]} completed, ${#skippedItems[@]} skipped, ${#failedItems[@]} failed"
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Interruption Handler
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function handleInterruption() {
    warning "Script interrupted by user"
    
    if [[ -n "${dialogPID}" || ( -n "${dialogCommandFile}" && -e "${dialogCommandFile}" ) ]]; then
        closeInspectMode "interrupt"
    fi
    
    cleanup
    exit 130
}

trap handleInterruption SIGINT SIGTERM



####################################################################################################
#
# Completion and Restart Functions
#
####################################################################################################

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Display Completion Dialog
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

function showCompletionDialog() {
    requireLoggedInUser "display completion dialog"

    local installedCount=0
    local alreadyInstalledCount=0
    local needsReviewCount=0
    local notInstalledCount=0
    local record=""
    local displayName=""
    local statusKey=""
    local dialogStatus=""
    local iconURL=""
    local subtitle=""
    local statusText=""
    local dialogTitle=""
    local dialogIcon=""
    local dialogMessage="Here's the status of your selected items, ${loggedInUserFirstname}.\n\n"
    local listItemsJSON=""
    local completionDialogJSON=""
    local jsonValidationError=""
    local retryCount=0
    local maxRetries=5

    for record in "${completionReportRecords[@]}"; do
        IFS=$'\t' read -r displayName statusKey dialogStatus iconURL subtitle statusText <<< "${record}"

        case "${statusKey}" in
            installed )
                ((installedCount++))
                ;;
            alreadyInstalled )
                ((alreadyInstalledCount++))
                ;;
            needsReview )
                ((needsReviewCount++))
                ;;
            notInstalled )
                ((notInstalledCount++))
                ;;
        esac
    done

    if [[ ${notInstalledCount} -gt 0 ]]; then
        dialogTitle="Completed with Errors"
        dialogIcon="SF=xmark.octagon.fill,weight=bold,colour1=#EB5545,colour2=#A61E16"
    elif [[ ${needsReviewCount} -gt 0 ]]; then
        dialogTitle="Completed with Warnings"
        dialogIcon="SF=exclamationmark.triangle.fill,weight=bold,colour1=#F8D84A,colour2=#D18E00"
    else
        dialogTitle="Processing Complete"
        dialogIcon="SF=checkmark.circle.fill,weight=bold,colour1=#63CA56,colour2=#2D7D2B"
    fi

    [[ ${installedCount} -gt 0 ]] && dialogMessage="${dialogMessage}**${installedCount}** installed and ready to use.\n"
    [[ ${alreadyInstalledCount} -gt 0 ]] && dialogMessage="${dialogMessage}**${alreadyInstalledCount}** already installed.\n"
    [[ ${needsReviewCount} -gt 0 ]] && dialogMessage="${dialogMessage}**${needsReviewCount}** need review.\n"
    [[ ${notInstalledCount} -gt 0 ]] && dialogMessage="${dialogMessage}**${notInstalledCount}** not installed.\n"

    listItemsJSON=$(buildCompletionReportListItemsJSON)

    createDialogRuntimeDirectory

    completionDialogJSONFile="${dialogRuntimeDirectory}/completionConfig.json"
    if ! : > "${completionDialogJSONFile}" 2>/dev/null; then
        completionDialogJSONFile=""
        fatal "Failed to create completion dialog JSON file"
    fi

    completionDialogJSON="{
    \"title\": \"$(escapeJSONString "${dialogTitle}")\",
    \"message\": \"$(escapeJSONString "${dialogMessage}")\",
    \"icon\": \"$(escapeJSONString "${dialogIcon}")\",
    \"button1text\": \"Close\",
    \"infotext\": \"$(escapeJSONString "${scriptVersion}")\",
    \"height\": ${dialogHeight},
    \"width\": 900,
    \"messagefont\": \"size=${fontSize}\",
    \"listitem\": ${listItemsJSON}
}"

    if ! /bin/cat > "${completionDialogJSONFile}" <<EOF
${completionDialogJSON}
EOF
    then
        rm -f -- "${completionDialogJSONFile}" 2>/dev/null
        completionDialogJSONFile=""
        fatal "Failed to write completion dialog JSON file"
    fi

    jsonValidationError=$(/usr/bin/plutil -convert json -o /dev/null "${completionDialogJSONFile}" 2>&1)
    if [[ $? -ne 0 ]]; then
        rm -f -- "${completionDialogJSONFile}" 2>/dev/null
        completionDialogJSONFile=""
        fatal "Completion dialog JSON is malformed: ${jsonValidationError}"
    fi

    prepareCompletionDialogConfigForUser

    while [[ ! -f "${completionDialogJSONFile}" || ! -r "${completionDialogJSONFile}" ]] && [[ ${retryCount} -lt ${maxRetries} ]]; do
        sleep 0.2
        ((retryCount++))
    done

    if [[ ! -f "${completionDialogJSONFile}" || ! -r "${completionDialogJSONFile}" ]]; then
        local unreadableCompletionDialogJSONFile="${completionDialogJSONFile}"
        rm -f -- "${completionDialogJSONFile}" 2>/dev/null
        completionDialogJSONFile=""
        fatal "Completion dialog JSON file (${unreadableCompletionDialogJSONFile}) is not readable after ${maxRetries} attempts"
    fi

    runAsUser "${loggedInUser}" "${dialogBinary}" --jsonfile "${completionDialogJSONFile}" 2>/dev/null

    rm -f -- "${completionDialogJSONFile}" 2>/dev/null
    completionDialogJSONFile=""

    notice "Completion dialog closed"
}



# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Restart Helpers
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Restarts only through loginwindow as the logged-in user, so apps can prompt to save and the user can cancel
function executeRestartAction() {
    currentLoggedInUser "false"

    if isSystemConsoleUser "${loggedInUser}" || ! /usr/bin/id -u "${loggedInUser}" >/dev/null 2>&1; then
        warning "No valid logged-in GUI user detected; restart command 'Restart Confirm' not sent."
        return 1
    fi

    if runAsUser "${loggedInUser}" /usr/bin/osascript -e 'tell app "loginwindow" to «event aevtrrst»' >>"${scriptLog}" 2>&1; then
        notice "Restart command 'Restart Confirm' sent for ${loggedInUser}."
        return 0
    fi

    warning "Failed to invoke restart command 'Restart Confirm' for ${loggedInUser}."
    return 1
}

function promptForRestart() {
    if [[ "${restartPromptEnabled}" != "true" ]] || [[ "${operationMode}" == "silent" ]]; then
        return 0
    fi

    requireLoggedInUser "display restart prompt"
    
    local rc
    local restartFontSize=$(( fontSize > 2 ? fontSize - 2 : fontSize ))
    
    "${dialogBinary}" \
        --title "Restart Recommended" \
        --infotext "${scriptVersion}" \
        --messagefont "size=${restartFontSize}" \
        --message "**A restart may be recommended after installing software or applying these changes.**\n\nWould you like to restart now?" \
        --icon "SF=restart.circle.fill,colour=#969899" \
        --buttonstyle "stack" \
        --hidedefaultkeyboardaction \
        --button1text "Restart Now" \
        --button2text "Later" \
        --height 400 \
        --width 400 2>/dev/null
    
    rc=$?
    
    if [[ ${rc} -eq 0 ]]; then
        notice "User chose to restart now"
        executeRestartAction
    else
        notice "User chose to restart later"
    fi
}



####################################################################################################
#
# Main Program
#
####################################################################################################

notice "SYM-Lite initialized successfully"
notice "Configuration: ${#installomatorLabels[@]} Installomator labels, ${#jamfPolicyItems[@]} Jamf policy items, ${#homebrewItems[@]} Homebrew items"
if [[ "${enableJamfPolicyItems:l}" != "true" ]]; then
    notice "Jamf policy items are disabled by configuration"
fi
if [[ "${enableHomebrewItems:l}" != "true" ]]; then
    notice "Homebrew items are disabled by configuration"
fi
notice "Operation mode: ${operationMode}"

# Phase 2: Show selection dialog
if ! showSelectionDialog; then
    fatal "No valid operations were selected; exiting."
fi
orderHomebrewLabelBeforeHomebrewItems
separateSelectedItemsByType

# Phase 3 & 4: Execute selected items via Inspect Mode
if ! executeSYMLiteItems; then
    fatal "Failed to execute selected items"
fi

# Phase 5: Display completion and prompt for restart
if [[ "${operationMode}" == "silent" ]]; then
    info "Silent mode enabled; skipping completion dialog and restart prompt"
else
    if [[ ${#completedItems[@]} -eq 0 && ${#failedItems[@]} -eq 0 ]]; then
        notice "All ${#skippedItems[@]} selected items were already installed; showing completion report without restart prompt"
    fi

    showCompletionDialog

    if [[ ${#completedItems[@]} -eq 0 && ${#failedItems[@]} -eq 0 ]]; then
        info "Skipping restart prompt because all selected items were already installed"
    else
        promptForRestart
    fi
fi

if [[ ${#failedItems[@]} -gt 0 ]]; then
    errorOut "${#failedItems[@]} item(s) failed: ${(j:, :)failedItems}"
    quitScript 1
fi

quitScript 0
