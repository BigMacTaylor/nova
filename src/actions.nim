# ========================================================================================
#
#                                   Nova
#                                 Actions
#
# ========================================================================================

proc handleInfoFallback(target: string): int =
  for cmd in ["flatpak", "snap"]:
    if hasCommand(cmd) and execCmd(cmd & " info " & target & " 2>/dev/null") == 0:
      return 0
  errorMsg("Could not find package info for \'", target, "\' natively or via Flatpak/Snap.")
  return 1

proc parseAction*(arg: string): Action =
  case arg.toLowerAscii()
  of "search": actSearch
  of "install": actInstall
  of "reinstall": actReinstall
  of "remove", "rm": actRemove
  of "autoremove": actAutoremove
  of "refresh", "update": actRefresh
  of "upgrade": actUpgrade
  of "repo-add", "add-repo", "add": actAddRepo
  of "repo-remove", "remove-repo": actRemoveRepo
  of "list": actListVersions
  of "list-repos": actListRepos
  of "list-installed": actListInstalled
  of "list-updates", "list-upgrades": actListUpdates
  of "status", "stat": actStatus
  of "show", "info": actInfo
  of "history": actHistory
  else: actUnknown

proc executeAction(pkgMan: string, action: Action, targets: seq[string]): int =
  ## Dispatches an action across native package managers and Git handlers,
  ## returning a final exit code.
  debug "executing action: ", action

  case action
  of actInstall:
    return installPkgs(pkgMan, targets)

  of actRemove:
    return removePkgs(pkgMan, targets)

  of actAddRepo:
    return addRepos(pkgMan, targets)

  of actRemoveRepo:
    return removeRepos(pkgMan, targets)

  of actRefresh:
    let exitCode = runNativeCommand(pkgMan, action)
    waitFor refreshGitRepos(pkgMan)
    return exitCode

  of actUpgrade:
    if targets.len > 0:
      return upgradePkgs(pkgMan, targets)
    else:
      let exitCode = runNativeCommand(pkgMan, action)
      waitFor upgradeGitRepos(pkgMan)
      return exitCode

  of actListRepos:
    styledEcho(fgWhite, styleBright, " System Repositories:", resetStyle)
    let exitCode = runNativeCommand(pkgMan, action)
    listGitRepos(pkgMan)
    return exitCode

  of actListInstalled:
    styledEcho(fgWhite, styleBright, " Installed System Packages:", resetStyle)
    let exitCode = runNativeCommand(pkgMan, action)
    listGitPkgs(pkgMan)
    return exitCode

  of actListUpdates:
    styledEcho(fgWhite, styleBright, " Available System Updates:", resetStyle)
    let exitCode = runNativeCommand(pkgMan, action)
    listGitUpdates(pkgMan)
    return exitCode

  of actListVersions:
    listPkgVersions(pkgMan, targets[0])
    return 0

  of actStatus:
    showPkgStatus(pkgMan, targets[0])
    return 0

  of actInfo:
    let targetStr = targets.mapIt(quoteShell(it)).join(" ")
    let nativeCmd = getNativeCommand(pkgMan, action, targetStr)
    let (output, exitCode) = execCmdEx(nativeCmd)
    if exitCode == 0:
      echo output.strip()
      return 0
    debug "Native lookup missed. Cascading down..."
    return handleInfoFallback(targetStr)

  of actSearch, actReinstall:
    let targetStr = targets.mapIt(quoteShell(it)).join(" ")
    return runNativeCommand(pkgMan, action, targetStr)

  of actAutoremove, actHistory:
    return runNativeCommand(pkgMan, action)

  of actUnknown:
    return 1
