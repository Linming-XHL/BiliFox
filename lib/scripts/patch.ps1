param(
    [string]$platform = ""
)

$env:GIT_AUTHOR_NAME = "ci"
$env:GIT_AUTHOR_EMAIL = "example@example.com"
$env:GIT_COMMITTER_NAME = "ci"
$env:GIT_COMMITTER_EMAIL = "example@example.com"

# TODO: remove
# https://github.com/flutter/flutter/issues/182281
$NewOverScrollIndicator = "362b1de29974ffc1ed6faa826e1df870d7bec75f";

# set `gestureSettings`
$BottomSheetAndroidPatch = "lib/scripts/bottom_sheet_android.patch"

$BottomSheetIOSFlutterPatch = "lib/scripts/bottom_sheet_ios_flutter.patch"
$BottomSheetIOSBiliFoxPatch = "lib/scripts/bottom_sheet_ios_bilifox.patch"

# handle bottom scroll event
$ScrollViewPatch = "lib/scripts/scroll_view.patch"

# use `TouchGestureRecognizer` on all platforms
$TextSelectionPatch = "lib/scripts/text_selection.patch"

$NavigatorPatch = "lib/scripts/navigator.patch"

$ImageAnimPatch = "lib/scripts/image_anim.patch"

# remove `_scheduleRebuild`
$LayoutBuilderPatch = "lib/scripts/layout_builder.patch"

$NavigationDrawerPatch = "lib/scripts/navigation_drawer.patch"

# apply text color to icon color
$PopupMenuPatch = "lib/scripts/popup_menu.patch"

# remove `Hero` effect
$FABPatch = "lib/scripts/fab.patch"

# https://github.com/flutter/flutter/issues/139890
# https://github.com/flutter/flutter/issues/174689
# separator support
# clamp handle offset
# widgetspan selection support
# clear selection when tapping outside
# free selection if there is only one text
# clamp dragging selection behavior on Android
# show selection menu if secondary tap position is in text region on desktop
$SelectableRegionPatch = "lib/scripts/selectable_region.patch"

# https://github.com/flutter/flutter/issues/132047
# https://github.com/flutter/flutter/issues/174689
$EditableTextPatch = "lib/scripts/editable_text.patch"

# set `selectAllOnFocus` to `false` by default
$TextFieldPatch = "lib/scripts/text_field.patch"

# notify `userScrollDirection` only if position is actually changing
$ScrollPositionPatch = "lib/scripts/scroll_position.patch"

# expose `_shouldIgnorePointer`
$ScrollablePatch = "lib/scripts/scrollable.patch"

# expose
$ScaffoldPatch = "lib/scripts/scaffold.patch"

# fix nested scrollable gesture
# custom `HorizontalDragGestureRecognizer` support
$ScrollableGesturePatch = "lib/scripts/scrollable_gesture.patch"

# expose
$DraggableScrollableSheetPatch = "lib/scripts/draggable_scrollable_sheet.patch"

# expose
$TextPatch = "lib/scripts/text.patch"

# expose
$TextPainterPatch = "lib/scripts/text_painter.patch"

$SliverPatch = "lib/scripts/sliver.patch"

$MediaQueryPatch = "lib/scripts/media_query.patch"

$HeroPatch = "lib/scripts/hero.patch"

$SliverListPatch = "lib/scripts/sliver_list.patch"

$SliverPersistentHeaderPatch = "lib/scripts/sliver_persistent_header.patch"

# TODO: remove
# https://github.com/flutter/flutter/issues/124078
# https://github.com/flutter/flutter/pull/183261
$NullSafetySelectableRegionPatch = "lib/scripts/null_safety_for_selectable_region.patch"

# TODO: remove
# https://github.com/flutter/flutter/issues/90223
$ModalBarrierPatch = "lib/scripts/modal_barrier.patch"

# TODO: remove
# https://github.com/flutter/flutter/issues/182466
$MouseCursorPatch = "lib/scripts/mouse_cursor.patch"

$GeetestIOSPatch = "lib/scripts/geetest_ios.patch"

$DoubleTapGesturePatch = "lib/scripts/double_tap_gesture.patch"

if ($platform.ToLower() -eq "ios") {
    git apply $BottomSheetIOSBiliFoxPatch
    if ($LASTEXITCODE -eq 0) {
        Write-Host "$BottomSheetIOSBiliFoxPatch applied"
    } else {
        throw "$LASTEXITCODE"
    }
    git apply $GeetestIOSPatch
    if ($LASTEXITCODE -eq 0) {
        Write-Host "$GeetestIOSPatch applied"
    } else {
        throw "$LASTEXITCODE"
    }
}

Set-Location $env:FLUTTER_ROOT

$picks   = @()
$reverts = @()
$patches = @($ModalBarrierPatch, $TextSelectionPatch, $MouseCursorPatch,
            $ImageAnimPatch, $LayoutBuilderPatch, $NavigationDrawerPatch,
            $PopupMenuPatch, $FABPatch, $NullSafetySelectableRegionPatch,
            $SelectableRegionPatch, $EditableTextPatch, $TextFieldPatch,
            $ScrollPositionPatch, $ScrollablePatch, $ScrollableGesturePatch,
            $DraggableScrollableSheetPatch, $ScaffoldPatch, $TextPatch,
            $TextPainterPatch, $SliverPatch,$DoubleTapGesturePatch,
            $MediaQueryPatch, $HeroPatch, $SliverListPatch, $SliverPersistentHeaderPatch)

switch ($platform.ToLower()) {
    "android" {
        $patches += $BottomSheetAndroidPatch
        $patches += $ScrollViewPatch
        $patches += $NavigatorPatch

        git reset --hard HEAD
    }
    "ios" {
        $patches += $ScrollViewPatch
        $patches += $BottomSheetIOSFlutterPatch
        $patches += $NavigatorPatch
    }
    "linux" {
        git reset --hard HEAD
    }
    "macos" {
    }
    "windows" {
    }
    default {}
}

foreach ($pick in $picks) {
    git stash
    git cherry-pick $pick --no-edit
    if ($LASTEXITCODE -eq 0) {
        git reset --soft HEAD~1
        Write-Host "$pick picked"
    } else {
        throw "$LASTEXITCODE"
    }
    git stash pop
}

foreach ($revert in $reverts) {
    git stash
    git revert $revert --no-edit
    if ($LASTEXITCODE -eq 0) {
        git reset --soft HEAD~1
        Write-Host "$revert reverted"
    } else {
        throw "$LASTEXITCODE"
    }
    git stash pop
}

foreach ($patch in $patches) {
    git apply "$env:GITHUB_WORKSPACE/$patch"
    if ($LASTEXITCODE -eq 0) {
        Write-Host "$patch applied"
    } else {
        throw "$LASTEXITCODE"
    }
}

Set-Location $env:GITHUB_WORKSPACE

$BottomSheetAndroidPatchMaterial = "lib/scripts/material/bottom_sheet_android.patch"

$BottomSheetIOSFlutterMaterialPatchMaterial = "lib/scripts/material/bottom_sheet_ios_flutter_material.patch"

$ModalBarrierPatchMaterial = "lib/scripts/material/modal_barrier_material.patch"

$NavigationDrawerPatchMaterial = "lib/scripts/material/navigation_drawer.patch"

$PopupMenuPatchMaterial = "lib/scripts/material/popup_menu.patch"

$FABPatchMaterial = "lib/scripts/material/fab.patch"

$TextFieldPatchMaterial = "lib/scripts/material/text_field.patch"

$ScaffoldPatchMaterial = "lib/scripts/material/scaffold.patch"

$TabsPatchMaterial = "lib/scripts/material/tabs.patch"

$HeroControllerPatchMaterial = "lib/scripts/material/hero_controller.patch"

$AppBarPatchMaterial = "lib/scripts/material/app_bar.patch"

$FlexibleSpaceBarPatchMaterial = "lib/scripts/material/flexible_space_bar.patch"

$patches_material = @($ModalBarrierPatchMaterial, $NavigationDrawerPatchMaterial, $PopupMenuPatchMaterial,
                    $FABPatchMaterial, $TextFieldPatchMaterial, $ScaffoldPatchMaterial, $TabsPatchMaterial,
                    $HeroControllerPatchMaterial, $AppBarPatchMaterial, $FlexibleSpaceBarPatchMaterial)

$PubCacheDir = "~/.pub-cache"

switch ($platform.ToLower()) {
    "android" {
        $patches_material += $BottomSheetAndroidPatchMaterial
    }
    "ios" {
        $patches_material += $BottomSheetIOSFlutterMaterialPatchMaterial
    }
    "linux" {
    }
    "macos" {
    }
    "windows" {
        $PubCacheDir = "$env:LOCALAPPDATA/Pub/Cache"
    }
    default {}
}

try {
    $MaterialUiDir = Get-ChildItem "$PubCacheDir/hosted/pub.dev" -Directory |
        Where-Object { $_.Name -like "material_ui-*" } |
        Select-Object -Last 1

    if ($MaterialUiDir) {
        Remove-Item -Path $MaterialUiDir.FullName -Recurse -Force
    }

    $CupertinoUiDir = Get-ChildItem "$PubCacheDir/hosted/pub.dev" -Directory |
        Where-Object { $_.Name -like "cupertino_ui-*" } |
        Select-Object -Last 1

    if ($CupertinoUiDir) {
        Remove-Item -Path $CupertinoUiDir.FullName -Recurse -Force
    }
} catch {
}

flutter pub get
if ($LASTEXITCODE -ne 0) {
    throw "flutter pub get failed ($LASTEXITCODE)"
}

# Patch the exact media_kit_video Git checkout used by this Flutter project,
# rather than guessing a location in the platform-specific pub cache.
$PackageConfigPath = Join-Path $env:GITHUB_WORKSPACE ".dart_tool/package_config.json"
$PackageConfig = Get-Content $PackageConfigPath -Raw | ConvertFrom-Json
$MediaKitVideo = $PackageConfig.packages | Where-Object { $_.name -eq "media_kit_video" } | Select-Object -First 1
if (-not $MediaKitVideo) {
    throw "media_kit_video is missing from package_config.json"
}
$ConfigUri = [System.Uri]::new((Resolve-Path $PackageConfigPath).Path)
$MediaKitVideoDir = [System.Uri]::new($ConfigUri, [string]$MediaKitVideo.rootUri).LocalPath
$MediaKitRepo = git -C $MediaKitVideoDir rev-parse --show-toplevel
if ($LASTEXITCODE -ne 0) {
    throw "Cannot identify media_kit_video Git checkout"
}
$MediaKitRevision = git -C $MediaKitRepo rev-parse HEAD
if ($LASTEXITCODE -ne 0 -or $MediaKitRevision -ne "d01a1ed264a5a360aeeaaa3b41aecd93a0dbb226") {
    throw "Unexpected media_kit_video revision: $MediaKitRevision"
}
$MediaKitRenderPatch = Join-Path $env:GITHUB_WORKSPACE "lib/scripts/media_kit_video_render.patch"
(Get-Content $MediaKitRenderPatch -Raw) -replace "`r`n", "`n" |
    Set-Content -NoNewline $MediaKitRenderPatch
# The Git checkout may already be patched in a reused pub cache.
git -C $MediaKitRepo apply --reverse --check $MediaKitRenderPatch 2>$null
if ($LASTEXITCODE -eq 0) {
    Write-Host "media_kit_video render patch already applied"
} else {
    git -C $MediaKitRepo apply --check $MediaKitRenderPatch
    if ($LASTEXITCODE -ne 0) { throw "media_kit_video render patch does not match" }
    git -C $MediaKitRepo apply $MediaKitRenderPatch
    if ($LASTEXITCODE -ne 0) { throw "media_kit_video render patch failed" }
    Write-Host "media_kit_video render patch applied"
}

# Linux renderer and event loop must not impose a fixed ELF SONAME. Apply
# after the existing render patch; both patches are checked against exact pins.
if ($platform.ToLower() -eq "linux") {
    $LinuxRuntimePatch = Join-Path $env:GITHUB_WORKSPACE "lib/scripts/media_kit_linux_runtime.patch"
    $NativeEventLoop = $PackageConfig.packages | Where-Object { $_.name -eq "media_kit_native_event_loop" } | Select-Object -First 1
    if (-not $NativeEventLoop) {
        throw "media_kit_native_event_loop is missing from package_config.json"
    }
    $NativeEventLoopDir = [System.Uri]::new($ConfigUri, [string]$NativeEventLoop.rootUri).LocalPath
    $NativeEventLoopRepo = git -C $NativeEventLoopDir rev-parse --show-toplevel
    if ($LASTEXITCODE -ne 0) { throw "Cannot identify media_kit_native_event_loop Git checkout" }
    $NativeEventLoopRevision = git -C $NativeEventLoopRepo rev-parse HEAD
    if ($LASTEXITCODE -ne 0 -or $NativeEventLoopRevision -ne "73771ec38176be2d984a3049c28177bce23b54a0") {
        throw "Unexpected media_kit_native_event_loop revision: $NativeEventLoopRevision"
    }
    $LinuxEventLoopPatch = Join-Path $env:GITHUB_WORKSPACE "lib/scripts/media_kit_linux_event_loop.patch"
    $LinuxPatches = @(
        @{ Repo = $MediaKitRepo; Patch = $LinuxRuntimePatch },
        @{ Repo = $NativeEventLoopRepo; Patch = $LinuxEventLoopPatch }
    )
    foreach ($entry in $LinuxPatches) {
        git -C $entry.Repo apply --reverse --check $entry.Patch 2>$null
        if ($LASTEXITCODE -eq 0) {
            Write-Host "Linux libmpv patch already applied: $($entry.Patch)"
        } else {
            git -C $entry.Repo apply --check $entry.Patch
            if ($LASTEXITCODE -ne 0) { throw "Linux libmpv patch does not match: $($entry.Patch)" }
            git -C $entry.Repo apply $entry.Patch
            if ($LASTEXITCODE -ne 0) { throw "Linux libmpv patch failed: $($entry.Patch)" }
            Write-Host "Linux libmpv patch applied: $($entry.Patch)"
        }
    }
}

$MaterialUiDir = Get-ChildItem "$PubCacheDir/hosted/pub.dev" -Directory |
    Where-Object { $_.Name -like "material_ui-*" } |
    Select-Object -Last 1

if (-not $MaterialUiDir) {
    throw "material_ui package not found in pub cache"
}

Write-Host "material_ui dir: $($MaterialUiDir.FullName)"

Get-ChildItem -Path "$env:GITHUB_WORKSPACE/lib/scripts/material" -Filter *.patch | ForEach-Object {
    (Get-Content $_.FullName -Raw) -replace "`r`n", "`n" | 
        Set-Content -NoNewline $_.FullName
}

cd $MaterialUiDir.FullName

foreach ($patch in $patches_material) {
    git apply "$env:GITHUB_WORKSPACE/$patch"
    if ($LASTEXITCODE -eq 0) {
        Write-Host "$patch applied"
    } else {
        throw "$LASTEXITCODE"
    }
}

$BottomSheetIOSFlutterPatchCupertino = "lib/scripts/cupertino/bottom_sheet_ios_flutter.patch"

$NavBarPatchCupertino = "lib/scripts/cupertino/nav_bar.patch"

$patches_cupertino = @($NavBarPatchCupertino)

switch ($platform.ToLower()) {
    "android" {
    }
    "ios" {
        $patches_cupertino += $BottomSheetIOSFlutterPatchCupertino
    }
    "linux" {
    }
    "macos" {
    }
    "windows" {
    }
    default {}
}

$CupertinoUiDir = Get-ChildItem "$PubCacheDir/hosted/pub.dev" -Directory |
    Where-Object { $_.Name -like "cupertino_ui-*" } |
    Select-Object -Last 1

if (-not $CupertinoUiDir) {
    throw "cupertino_ui package not found in pub cache"
}

Write-Host "cupertino_ui dir: $($CupertinoUiDir.FullName)"

Get-ChildItem -Path "$env:GITHUB_WORKSPACE/lib/scripts/cupertino" -Filter *.patch | ForEach-Object {
    (Get-Content $_.FullName -Raw) -replace "`r`n", "`n" | 
        Set-Content -NoNewline $_.FullName
}

cd $CupertinoUiDir.FullName

foreach ($patch in $patches_cupertino) {
    git apply "$env:GITHUB_WORKSPACE/$patch"
    if ($LASTEXITCODE -eq 0) {
        Write-Host "$patch applied"
    } else {
        throw "$LASTEXITCODE"
    }
}
