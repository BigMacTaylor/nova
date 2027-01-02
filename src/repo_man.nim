# ========================================================================================
#
#                                   Nova
#                               Repo Manager
#
# ========================================================================================

type RateLimitError = object of CatchableError
type AuthError = object of CatchableError

proc matchesArch*(assetName: string, cpuArch: string): bool =
  ## Returns true if the asset name explicitly matches the requested architecture.
  let isAmd64 = cpuArch == "amd64"
  let isArm64 = cpuArch == "arm64"
  let isArm32 = cpuArch == "arm"

  result =
    (isAmd64 and ("amd64" in assetName or "x86_64" in assetName)) or
    (isArm64 and ("arm64" in assetName or "aarch64" in assetName)) or
    (isArm32 and ("armv7" in assetName or "armhf" in assetName)) or
    (not isAmd64 and not isArm64 and not isArm32 and cpuArch in assetName)

proc isUniversal*(assetName: string): bool =
  ## Returns true if the asset name doesn't include a specific architecture.
  if "universal" in assetName or "multi" in assetName or
    "all" in assetName or "noarch" in assetName:
    return true

  let hasArch =
    assetName.contains("x86_64") or
    assetName.contains("amd64") or
    assetName.contains("arm64") or
    assetName.contains("aarch64") or
    assetName.contains("arm") or
    assetName.contains("386") or
    assetName.contains("mips")

  result = not hasArch

proc getBestAsset*(releasesJson: JsonNode, repoPath, pkgMan, cpuArch: string,
  includePrereleases, preferMusl: bool): RepoData =
  ## Filters and scores assets from releases, returning a completed RepoData structure.
  # Fallback return empty
  result = (name: "", prerelease: false, preferMusl: false, pkgName: "",
    pkgType: Binary, version: "", downloadUrl: "")

  # Guard against nil or unexpected JSON root types
  if releasesJson.isNil or releasesJson.kind notin {JArray, JObject}:
    return result

  var bestRelease: JsonNode = nil
  var bestAsset: JsonNode = nil
  var bestScore = -1
  var finalPkgType = Binary

  let pkgExtension = case pkgMan
    of "apt", "nala": "deb"
    of "dnf", "yum", "zypper": "rpm"
    of "pacman": "pkg.tar.zst"
    of "apk": "apk"
    else: ""

  # Normalize JSON structure to always be an array sequence
  let releases =
    if releasesJson.kind == JArray: releasesJson
    else: (let a = newJArray(); a.add(releasesJson); a)

  # Search through releases (optionally prereleases)
  for release in releases:
    if release.isNil or release.kind != JObject:
      continue

    let rawTagName = release.getOrDefault("tag_name").getStr("")
    if rawTagName.len == 0:
      debug "Skipping release entry with missing tag_name"
      continue

    let tagName = rawTagName.toLowerAscii()
    debug "Found release: ", tagName, " for repo: ", repoPath
    let isPrerelease = release.getOrDefault("prerelease").getBool(false)
    let assets = release.getOrDefault("assets")

    if assets.kind != JArray or assets.len == 0:
      debug "No compiled assets found"
      continue

    # Calculate release tier score base
    # Asset Release Weight (Base 0, 100, or 200)
    var releaseScore = 200 # Default to Stable

    # Filter pre-releases if not included
    if not includePrereleases:
      if isPrerelease:
        continue
      const preReleaseKeywords = ["alpha", "beta", "dev", "nightly", "preview", "rc"]
      var isUnstable = false
      for kw in preReleaseKeywords:
        if kw in tagName:
          isUnstable = true
          break
      if isUnstable:
        continue

    # If this release tier can't beat the current best score, skip it
    if releaseScore + 35 < bestScore:
      continue

    # Search through assets
    for asset in assets:
      if asset.isNil or asset.kind != JObject:
        continue

      let rawAssetName = asset.getOrDefault("name").getStr("")
      let downloadUrl = asset.getOrDefault("browser_download_url").getStr("")
      if rawAssetName.len == 0 or downloadUrl.len == 0:
        continue

      let assetName = rawAssetName.toLowerAscii()
      debug "Found asset: ", assetName

      # Block non-Linux formats, checksums, and metadata files
      const blockedTags = [
        ".exe", ".msi", ".dmg", "windows", "win32", "win64",
        "macos", "darwin", "apple", "osx", "freebsd", "openbsd", "netbsd",
        "bsd",
        "android", "haiku", "dragonfly", "solaris", "sunos", "illumos",
        "omnios",
        "sha256", "sha512", "sha2-", "sha1", "md5", "checksum", "shasums",
        ".sig", ".asc", ".minisig", ".pem", ".sbom", ".json", ".txt", ".md"
      ]

      # Only check the end for pkg so it doesnt block pacman packages(.pkg.tar.zst)
      var skipAsset = assetName.endsWith(".pkg") or assetName.startsWith("_") or
          assetName.startsWith(".")

      for tag in blockedTags:
        if tag in assetName:
          skipAsset = true
          break

      if skipAsset:
        continue

      # Prefered Format Weight (0 to 30)
      var formatScore = -1
      var detectedType: PkgType
      let archMatch = matchesArch(assetName, cpuArch)
      let universalMatch = isUniversal(assetName)

      # Native packages (.deb, .rpm, .pkg.tar.zst, .apk)
      if pkgExtension.len > 0 and assetName.endsWith("." & pkgExtension):
        detectedType = case pkgExtension
          of "deb": Deb
          of "rpm": Rpm
          of "pacman", "pkg.tar.zst": Pacman
          of "apk": Apk
          else: Binary
        if archMatch: formatScore = 30 # Highest priority
        elif universalMatch: formatScore = 28 # Slightly lower score so exact matches win
        else: continue

      # Appimages
      elif assetName.endsWith(".appimage"):
        detectedType = AppImage
        if archMatch: formatScore = 20 # Mid priority
        elif universalMatch: formatScore = 18 # Slightly lower score so exact matches win
        else: continue

      # Binaries
      elif assetName.endsWith(".tar.gz") or assetName.endsWith(".tgz") or
        assetName.endsWith(".tar.xz") or assetName.endsWith(".txz") or
        assetName.endsWith(".zip") or not assetName.contains("."):

        detectedType = Binary
        let hasLinux = "linux" in assetName
        if archMatch:
          formatScore = if hasLinux: 12 else: 10 # Low priority
        elif universalMatch:
          formatScore = if hasLinux: 9 else: 8 # Slightly lower score so exact matches win
        else:
          continue

      # Skip documentation, shasums, or source code
      else:
        continue

      # Prefered Lib Weight (0 or 5)
      let isMusl = "musl" in assetName
      let libScore = if isMusl == preferMusl: 5 else: 0

      # Calculate Total Asset Score
      let totalScore = releaseScore + formatScore + libScore

      if totalScore > bestScore:
        bestScore = totalScore
        bestRelease = release
        bestAsset = asset
        finalPkgType = detectedType

        # Found stable, native, preferred-lib package
        if bestScore == 235: break

    # Found stable, native/appimage
    if bestScore > 210:
      break
    else:
      debug "Package score: ", bestScore, ". Skipping..."

  # Process and return best matching asset
  if bestAsset != nil and bestRelease != nil:
    debug "Selected payload: ", bestAsset["name"].getStr()
    debug "Asset Score: ", $bestScore
    debug "Asset Tag Name: ", bestRelease["tag_name"].getStr()
    debug "Asset URL: ", bestAsset["browser_download_url"].getStr()

    return (
      name: repoPath,
      prerelease: includePrereleases,
      preferMusl: preferMusl,
      pkgName: getPackageName(bestAsset["name"].getStr()),
      pkgType: finalPkgType,
      version: normalizeVersion(bestRelease["tag_name"].getStr()),
      downloadUrl: bestAsset["browser_download_url"].getStr()
    )
  return result

proc getGithubHeaders(): HttpHeaders =
  result = newHttpHeaders({"User-Agent": "Nova-Package-Manager"})
  let token = getEnv("GITHUB_TOKEN").strip()
  if token.len > 0:
    result["Authorization"] = "Bearer " & token

proc getReleasesJson(repoPath: string, includePrereleases: bool): Future[
    JsonNode] {.async.} =
  ## Handles API network routing.
  result = newJNull()
  let ctx = if disableSslFlag: newContext(
      verifyMode = CVerifyNone) else: newContext()
  let client = newAsyncHttpClient(sslContext = ctx)
  client.headers = getGithubHeaders()
  client.timeout = 30000

  let url =
    if includePrereleases:
     "https://api.github.com/repos/" & repoPath & "/releases"
    else:
     "https://api.github.com/repos/" & repoPath & "/releases/latest"

  try:
    let response = await client.getContent(url)
    result = parseJson(response)
  except HttpRequestError as e:
    if "401" in e.msg:
      raise newException(AuthError, e.msg)
    elif "403" in e.msg:
      raise newException(RateLimitError, e.msg)
    elif "404" in e.msg:
      if includePrereleases:
        debug "Repository or releases not found (404): ", repoPath
      else:
        debug "No latest release found, searching for releases..."
        let fallbackUrl = "https://api.github.com/repos/" & repoPath & "/releases"
        try:
          let response = await client.getContent(fallbackUrl)
          result = parseJson(response)
        except HttpRequestError as fallbackError:
          debug "Failed to fetch data: ", fallbackError.msg
          if "401" in fallbackError.msg:
            raise newException(AuthError, fallbackError.msg)
          if "403" in fallbackError.msg:
            raise newException(RateLimitError, fallbackError.msg)
    else:
      raise e
  finally:
    client.close()

# ----------------------------------------------------------------------------------------
#                                    Repo Data
# ----------------------------------------------------------------------------------------

proc getRepoData(pkgMan, repoPath: string, prerelease,
    preferMusl: bool): Future[RepoData] {.async.} =
  ## Fetches and scores assets in repo to discover an installable package.
  infoMsg("Fetching latest release for \'", repoPath, "\'...")

  # Fallback return empty
  result = (name: "", prerelease: false, preferMusl: false, pkgName: "",
    pkgType: Binary, version: "", downloadUrl: "")

  var releasesJson: JsonNode

  try:
    releasesJson = await getReleasesJson(repoPath, prerelease)
  except AuthError:
    errorMsg("GitHub API authentication failed (401 Unauthorized).")
    infoMsg("Tip: Your GITHUB_TOKEN may be expired or invalid. Update or unset GITHUB_TOKEN and try again.")
    return result
  except RateLimitError:
    errorMsg("GitHub API rate limit exceeded (403 Forbidden).")
    if getEnv("GITHUB_TOKEN").strip().len == 0:
      infoMsg("Tip: Export GITHUB_TOKEN in your shell to increase API limit.")
    return result
  except JsonParsingError:
    errorMsg("Failed to parse GitHub API response for \'", repoPath, "\'.")
    return result
  except CatchableError as e:
    errorMsg("Network error trying to get latest release for \'", repoPath,
        "\': ", e.msg)
    return result

  # Guard against failed API fetches returning nil or JNull
  if releasesJson.isNil or releasesJson.kind == JNull:
    errorMsg("Could not find repository or releases for \'", repoPath, "\'")
    return result

  # Get best matching asset from releases
  let matchedRepo = getBestAsset(releasesJson, repoPath, pkgMan, hostCPU,
      prerelease, preferMusl)
  if matchedRepo.downloadUrl.len > 0:
    successMsg("Found installable package \'", matchedRepo.pkgName,
        "\' version: ", matchedRepo.version)
    return matchedRepo

  errorMsg("Could not find installable package for: ", repoPath)
  return result

# ----------------------------------------------------------------------------------------
#                                    Upgrade
# ----------------------------------------------------------------------------------------

proc upgradeGitRepos(pkgMan: string) {.async.} =
  if not fileExists(repoFile):
    warnMsg("Repository manifest not found. Skipping git packages.")
    return

  let repoList = loadOrCreateRepoList(repoFile)
  if repoList.len == 0:
    return

  infoMsg("Checking installed packages against manifest...")

  for entry in repoList:
    let pkgName = entry.getOrDefault("pkg_name").getStr("")
    let manifestVer = entry.getOrDefault("version").getStr("")
    let downloadUrl = entry.getOrDefault("download_url").getStr("")
    let pkgType =
      try: parseEnum[PkgType](entry.getOrDefault("pkg_type").getStr("Binary"))
      except ValueError: Binary

    if pkgName.len == 0 or downloadUrl.len == 0:
      debug "Skipping incomplete or malformed entry in manifest."
      continue

    # Get currently installed version
    let installedVer = getInstalledVersion(pkgMan, pkgName, pkgType)
    if installedVer.len == 0:
      debug "Package \'", pkgName, "\' not found on host system. Skipping..."
      continue

    if installedVer == "unknown":
      warnMsg("Package \'", pkgName, "\' is unversioned. Skipping...")
      continue

    # Check if it's out of date
    if compareVersionStrings(manifestVer, installedVer) == 1:
      infoMsg(
        "Upgrade detected for '" & pkgName & "': Local (" & installedVer &
          ") -> Tracked (" & manifestVer & ")")

      # Install Package
      discard waitFor installGitPkg(pkgMan, entry)

    else:
      debug pkgName, " [", installedVer, "] is already current."

  successMsg("All packages are up to date!")

# ----------------------------------------------------------------------------------------
#                                    Refresh
# ----------------------------------------------------------------------------------------

proc refreshGitRepos(pkgMan: string) {.async.} =
  let repoList = loadOrCreateRepoList(repoFile)
  if repoList.len == 0:
    infoMsg("Repository manifest is empty. Nothing to update.")
    return

  infoMsg("Checking Git repos for updates...")

  var futures: seq[Future[RepoData]] = @[]
  var mappedRepos: seq[JsonNode] = @[]

  for entry in repoList:
    if entry.hasKey("repo"):
      let repoPath = entry["repo"].getStr()
      let prerelease = entry.getOrDefault("prerelease").getBool(false)
      let preferMusl = entry.getOrDefault("prefer_musl").getBool(false)
      futures.add(getRepoData(pkgMan, repoPath, prerelease, preferMusl))
      mappedRepos.add(entry)

  try:
    discard await all(futures)
  except CatchableError as e:
    debug("Some repository updates encountered network issues: ", e.msg)

  var updatedCount = 0
  for i, future in futures:
    let entry = mappedRepos[i]

    # Check if asynchronous operation succeeded before reading
    if not future.finished or future.failed:
      let repoName = entry.getOrDefault("repo").getStr("unknown")
      warnMsg("Skipping update check for \'", repoName, "\' due to network failure.")
      continue

    let repoData = future.read()
    let oldVersion = entry.getOrDefault("version").getStr("")
    let oldUrl = entry.getOrDefault("download_url").getStr("")

    if repoData.version.len > 0 and (oldVersion != repoData.version or
        oldUrl.len == 0):
      if oldVersion != repoData.version:
        infoMsg(
          "New version found for " & repoData.name & ": " &
          (if oldVersion.len > 0: oldVersion else: "Unknown") & " -> " &
          repoData.version
        )
      else:
        infoMsg("Updated package metadata for " & repoData.name)

      entry["version"] = newJString(repoData.version)
      entry["download_url"] = newJString(repoData.downloadUrl)
      entry["pkg_name"] = newJString(repoData.pkgName)
      entry["pkg_type"] = newJString($repoData.pkgType)
      inc(updatedCount)

  if updatedCount > 0:
    try:
      writeFile(repoFile, repoList.pretty())
    except IOError:
      errorMsg("Could not save changes to manifest.")
      return

  successMsg("Successfully updated manifest.")

# ----------------------------------------------------------------------------------------
#                                    Remove
# ----------------------------------------------------------------------------------------

proc removeGitRepo(repoInput: string): bool =
  if not fileExists(repoFile):
    warnMsg("Repository manifest not found. Nothing to remove.")
    return false

  let targetRepo = getRepoName(repoInput)
  let repoList = loadOrCreateRepoList(repoFile)
  let updatedList = newJArray()
  var removed = false

  for entry in repoList:
    if entry.hasKey("repo") and
        entry["repo"].getStr().toLowerAscii() == targetRepo.toLowerAscii():
      removed = true
    else:
      updatedList.add(entry)

  if removed:
    try:
      writeFile(repoFile, updatedList.pretty())
      successMsg("Removed \'", targetRepo, "\' from manifest.")
      return true
    except IOError:
      errorMsg("Could not save changes to manifest.")
      return false
  else:
    errorMsg("Repository \'", targetRepo, "\' not found.")
    return false

proc removeRepos*(pkgMan: string, targets: seq[string]): int =
  ## Removes Git repositories from the manifest and forwards native targets to the system package manager.
  var hasErrors = false
  var nativeTargets: seq[string] = @[]

  for target in targets:
    if getSourceType(target) in {srcGithubRepo, srcGitlabRepo}:
      if not removeGitRepo(target):
        hasErrors = true
    else:
      nativeTargets.add(target)

  if nativeTargets.len > 0:
    let quotedTargets = nativeTargets.mapIt(quoteShell(it)).join(" ")
    let nativeExit = runNativeCommand(pkgMan, actRemoveRepo, quotedTargets)
    if nativeExit != 0:
      return nativeExit

  return if hasErrors: 1 else: 0

# ----------------------------------------------------------------------------------------
#                                    Add
# ----------------------------------------------------------------------------------------

proc addGitRepo(pkgMan, repoInput: string, overwrite = false): Future[
    bool] {.async.} =
  debug "addGitRepo, ", repoInput
  let repoPath = getRepoName(repoInput)
  if repoPath.len == 0 or not repoPath.contains("/"):
    errorMsg("Invalid repository format. Use 'owner/repo' or a full GitHub URL.")
    return false

  let repoList = loadOrCreateRepoList(repoFile)
  var entryIndex = -1

  for i, entry in repoList.elems:
    let entryRepo = entry.getOrDefault("repo").getStr("").toLowerAscii()
    if entryRepo.len > 0 and entryRepo == repoPath.toLowerAscii():
      entryIndex = i
      break

  if entryIndex != -1 and not overwrite:
    infoMsg("Repository \'", repoPath, "\' is already in manifest.")
    return true

  let repoData = await getRepoData(pkgMan, repoPath, prereleaseFlag, preferMuslFlag)
  if repoData.version == "":
    errorMsg("Could not add repo \'", repoPath, "\'")
    return false

  let newEntry = %*{
    "repo": repoData.name,
    "prerelease": repoData.prerelease,
    "prefer_musl": repoData.preferMusl,
    "pkg_name": repoData.pkgName,
    "pkg_type": repoData.pkgType,
    "version": repoData.version,
    "download_url": repoData.downloadUrl,
  }

  if entryIndex != -1:
    repoList.elems[entryIndex] = newEntry
  else:
    repoList.add(newEntry)

  try:
    writeFile(repoFile, repoList.pretty())
    if entryIndex != -1:
      successMsg("Updated \'", repoPath, "\' in manifest")
    else:
      successMsg("Added \'", repoPath, "\' to manifest")
    return true
  except IOError:
    errorMsg("Could not save changes to manifest.")
    return false

proc addRepos*(pkgMan: string, targets: seq[string]): int =
  ## Adds Git repositories to the manifest and forwards native targets (e.g., PPAs) to the system package manager.
  var hasErrors = false
  var nativeTargets: seq[string] = @[]

  for target in targets:
    if getSourceType(target) in {srcGithubRepo, srcGitlabRepo}:
      if not waitFor addGitRepo(pkgMan, target):
        hasErrors = true
    else:
      nativeTargets.add(target)

  if nativeTargets.len > 0:
    let quotedTargets = nativeTargets.mapIt(quoteShell(it)).join(" ")
    let nativeExit = runNativeCommand(pkgMan, actAddRepo, quotedTargets)
    if nativeExit != 0:
      return nativeExit

  return if hasErrors: 1 else: 0
