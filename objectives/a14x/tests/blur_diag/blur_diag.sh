# MOD_NAME="TEST blur_diag: dump blur code (SystemUI, framework, SecSettings) + Settings display/seekbar examples"

# Read-only. Collects what is needed to add a "blur intensity" slider to Settings:
#   - every blur-related smali class + every smali file/string that mentions blur (SystemUI, framework, services, SecSettings)
#   - SecSettings resources that mention blur, the Display settings XML, existing SeekBar preference classes
#   - floating-feature lines about blur (stock vs base)
# Output goes to /tmp/test_artifacts (attached to the run by build.yml), then the build stops on purpose.

LOG_BEGIN "TEST blur_diag"

_BD_OUT=/tmp/test_artifacts
_BD_TMP=$(mktemp -d)
mkdir -p "$_BD_OUT"
: > "$_BD_OUT/summary.txt"

_BD_SDK=$(INSTALL_FRAMEWORK) || true

# 1) smali dumps: blur classes (copied), files that mention blur (listed), blur string constants (listed)
for _T in SystemUI.apk SecSettings.apk framework.jar services.jar; do
    _N="${_T%.*}"
    _F=$(FIND_TARGET "$_T") || { echo "$_T: not found" >> "$_BD_OUT/summary.txt"; continue; }
    DECOMPILE "${_F#$WORKSPACE/}" || { echo "$_T: decompile failed" >> "$_BD_OUT/summary.txt"; continue; }
    _WD="$(dirname "$_F")/${_T}_decompiled"

    find "$_WD" -type f -iname '*blur*.smali' | sed "s|^$_WD/||" | sort > "$_BD_OUT/blur_classes_${_N}.txt"
    grep -rIli 'blur' --include='*.smali' "$_WD" 2>/dev/null | sed "s|^$_WD/||" | sort > "$_BD_OUT/blur_mentions_${_N}.txt"
    grep -rIni 'const-string.*blur' --include='*.smali' "$_WD" 2>/dev/null | sed "s|^$_WD/||" | head -n 3000 > "$_BD_OUT/blur_strings_${_N}.txt"

    # copy the blur classes themselves (cap size and count so the artifact stays small)
    _C=0
    while IFS= read -r _R; do
        [[ -f "$_WD/$_R" ]] || continue
        [[ $(stat -c %s "$_WD/$_R") -gt 300000 ]] && continue
        mkdir -p "$_BD_OUT/smali_${_N}/$(dirname "$_R")"
        cp "$_WD/$_R" "$_BD_OUT/smali_${_N}/$_R"
        _C=$((_C + 1)); [[ $_C -ge 300 ]] && break
    done < "$_BD_OUT/blur_classes_${_N}.txt"

    echo "$_T: blur classes=$(wc -l < "$_BD_OUT/blur_classes_${_N}.txt") files-mentioning-blur=$(wc -l < "$_BD_OUT/blur_mentions_${_N}.txt") string-constants=$(wc -l < "$_BD_OUT/blur_strings_${_N}.txt") copied=$_C" >> "$_BD_OUT/summary.txt"

    # SecSettings only: existing SeekBar preference classes and Display settings fragments/controllers
    if [[ "$_T" == "SecSettings.apk" ]]; then
        find "$_WD" -type f \( -iname '*SeekBarPreference*.smali' -o -iname '*SeekBarController*.smali' \) | sed "s|^$_WD/||" | sort > "$_BD_OUT/seekbar_classes.txt"
        find "$_WD" -type f -ipath '*settings/display/*' -iname '*.smali' | sed "s|^$_WD/||" | sort | head -n 400 > "$_BD_OUT/display_classes.txt"
        _C=0
        while IFS= read -r _R; do
            [[ -f "$_WD/$_R" ]] || continue
            mkdir -p "$_BD_OUT/smali_seekbar/$(dirname "$_R")"; cp "$_WD/$_R" "$_BD_OUT/smali_seekbar/$_R"
            _C=$((_C + 1)); [[ $_C -ge 12 ]] && break
        done < "$_BD_OUT/seekbar_classes.txt"
    fi
done

# 2) SecSettings resources (needs a resource decode, DECOMPILE above skips resources): blur strings/xml + Display settings xml
_SS=$(FIND_TARGET "SecSettings.apk") || true
if [[ -n "$_SS" ]]; then
    java -jar "$PREBUILTS/apktool/apktool.jar" d -s -f -o "$_BD_TMP/ss_res" -p "$FRAMEWORK_DIR" -t "$_BD_SDK" "$_SS" >/dev/null 2>&1 || \
        echo "SecSettings resource decode failed" >> "$_BD_OUT/summary.txt"
    if [[ -d "$_BD_TMP/ss_res/res" ]]; then
        grep -rIli 'blur' "$_BD_TMP/ss_res/res" 2>/dev/null | sed "s|^$_BD_TMP/ss_res/||" | sort > "$_BD_OUT/res_mentioning_blur.txt"
        grep -rIni 'blur' "$_BD_TMP/ss_res/res/values/strings.xml" 2>/dev/null | head -n 200 > "$_BD_OUT/res_blur_strings.txt"
        ls "$_BD_TMP/ss_res/res/xml" 2>/dev/null | grep -i 'display' > "$_BD_OUT/res_xml_display_files.txt"
        mkdir -p "$_BD_OUT/res_xml"
        for _X in $(ls "$_BD_TMP/ss_res/res/xml" 2>/dev/null | grep -iE '^(sec_)?display_settings.*\.xml$' | head -n 8); do
            cp "$_BD_TMP/ss_res/res/xml/$_X" "$_BD_OUT/res_xml/$_X"
        done
        # a few existing slider screens for reference (font size / screen zoom / brightness style prefs)
        grep -rIl 'SeekBarPreference\|seekbar' "$_BD_TMP/ss_res/res/xml" 2>/dev/null | head -n 8 | while read -r _X; do
            cp "$_X" "$_BD_OUT/res_xml/seekbar_$(basename "$_X")"
        done
    fi
fi

# 3) floating features about blur, stock vs base
_BD_STOCK=$(GET_PARTITION_PATH "system" "stock" 2>/dev/null) || true
_BD_BASE=$(GET_PARTITION_PATH "system") || true
for _R in "stock:$_BD_STOCK" "base:$_BD_BASE"; do
    _N="${_R%%:*}"; _D="${_R#*:}"
    [[ -f "$_D/etc/floating_feature.xml" ]] && grep -i 'blur' "$_D/etc/floating_feature.xml" > "$_BD_OUT/ff_blur_${_N}.txt" 2>/dev/null
done

ls -l "$_BD_OUT" > "$_BD_OUT/ls.txt" 2>&1 || true
rm -rf "$_BD_TMP"

LOG_END "blur_diag done"
ERROR_EXIT "blur_diag: diagnostics only, stopping on purpose (run with upload_cloud OFF)"
