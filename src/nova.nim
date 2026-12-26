# ========================================================================================
#
#                                   Nova
#                               by Mac Taylor
#
# ========================================================================================

const version = "0.1.1"

import std/[json, os, posix, osproc, strutils, asyncdispatch]
import std/[sequtils, httpclient, terminal, unicode, parseopt]
import std/[streams, net]

type Action* = enum
  actSearch
  actAddRepo
  actInstall
  actReinstall
  actRemove
  actRemoveRepo
  actAutoremove
  actRefresh
  actUpgrade
  actListVersions
  actListRepos
  actListInstalled
  actListUpdates
  actInfo
  actStatus
  actHistory
  actUnknown

type SourceType* = enum
  srcLocalFile
  srcPpa
  srcGithubRepo
  srcGitlabRepo
  srcGenericUrl

type PkgType* = enum
  Deb
  Rpm
  Pacman
  Apk
  AppImage
  Flatpak
  Snap
  Binary
  Source

type RepoData* = tuple
  name: string         # Repository Name (e.g., "sharkdp/bat")
  prerelease: bool     # Include repos tagged prerelease
  preferMusl: bool     # Prefer musl over glibc
  pkgName: string      # Native Package Name (e.g., "bat")
  pkgType: PkgType     # Deb, Binary, AppImage etc.
  version: string      # Release Tag (e.g., "v0.24.0")
  downloadUrl: string  # Download URL

func getDataDir(): string =
  # Get XDG_DATA_HOME or default "~/.local/share"
  let dir = getEnv("XDG_DATA_HOME", os.getHomeDir() / ".local/share")
  return dir / "nova"

let repoFile = getDataDir() / "repositories.json"
var preferMuslFlag = false
var prereleaseFlag = false
var disableSslFlag = false

proc installGitPkg(pkgMan: string, pkgEntry: JsonNode) {.async.}
include /[ui, help, commands, parsers, repo_man, packages]
include /[list, pkg_man, status, versions, actions]

# ----------------------------------------------------------------------------------------
#                                    Main
# ----------------------------------------------------------------------------------------

proc main() =
  var p = initOptParser(
    commandLineParams(), 
    shortNoVal = {'h', 'v'}, 
    longNoVal = @["help", "version", "musl", "prerelease", "no-verify"]
  )

  var firstAction = ""
  var targets: seq[string] = @[]

  while true:
    p.next()
    case p.kind
    of cmdEnd:
      break
    of cmdLongOption, cmdShortOption:
      case p.key.toLowerAscii()
      of "h", "help":
        printHelp()
        quit(0)
      of "help-all":
        printDetailedHelp()
        quit(0)
      of "v", "version":
        echo "nova version: " & version
        quit(0)
      of "musl":
        preferMuslFlag = true
      of "prerelease":
        prereleaseFlag = true
      of "no-verify":
        disableSslFlag = true
      else:
        errorMsg("Unknown option \'", p.key, "\'")
        infoMsg("Use -h for help \n")
        quit(1)
    of cmdArgument:
      if firstAction.len == 0:
        firstAction = p.key
      else:
        targets.add(p.key)

  if firstAction.len == 0:
    printHelp()
    quit(0)

  let action = parseAction(firstAction) 
  case action
  of actUnknown:
    errorMsg("Unknown action \'", firstAction, "\'")
    infoMsg("Use -h for help \n")
    quit(1)

  of actAddRepo, actSearch, actInstall, actReinstall, actRemove, actRemoveRepo, actInfo:
    if targets.len == 0:
      errorMsg("The \'", firstAction, "\' command requires at least one argument.")
      quit(1)

  of actStatus, actListVersions:
    if targets.len == 0:
      errorMsg("The \'", firstAction, "\' command requires at least one argument.")
      quit(1)
    elif targets.len > 1:
      errorMsg("The \'", firstAction, "\' command only accepts one argument.")
      quit(1)

  of actAutoremove, actRefresh:
    if targets.len > 0:
      errorMsg("The \'", firstAction, "\' command doesn't accept an argument.")
      quit(1)

  else: discard

  var targetStr = targets.join(" ")
  let pkgMan = getPackageManager()
  if pkgMan == "unknown":
    errorMsg("Could not detect system package manager.")
    quit(1)

  # Run actions before native commands
  runPreExecutionHooks(pkgMan, action, targetStr, targets)

  # Execute standard native commands
  let exitCode = runNativeCommand(pkgMan, action, targetStr)

  # Run actions after native commands
  runPostExecutionHooks(pkgMan, action, targetStr)

  # Clean up file system caches
  if targetStr.contains(getTempDir()):
    discard tryRemoveFile(targetStr)
    try: removeDir(getTempDir() / "nova-cache-" & $getuid())
    except CatchableError: discard
        
  quit(exitCode)

if isMainModule:
  main()
