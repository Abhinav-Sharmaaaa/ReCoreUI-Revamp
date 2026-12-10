# MOD_NAME="TEST ssrm_diag: ssrm/siop/freecess files + ssrm.jar config paths (stock vs base)"

# Read-only. Writes to /tmp/test_artifacts (attached to the run by build.yml), then stops the build.
# Answers: which ssrm/siop/thermal policy files exist in stock A14 vs the S23 FE base, which config
# paths ssrm.jar reads, and what ProcessRestrictionManager.<init> does at line 68.

LOG_BEGIN "TEST ssrm_diag"

_SD_OUT=/tmp/test_artifacts
_SD_TMP=$(mktemp -d)
mkdir -p "$_SD_OUT"

_SD_STOCK=$(GET_PARTITION_PATH "system" "stock") || ERROR_EXIT "ssrm_diag: stock system not found"
_SD_WS=$(GET_PARTITION_PATH "system")            || ERROR_EXIT "ssrm_diag: workspace system not found"
_SD_BAK="$PREBUILTS/smali/baksmali.jar"
[[ -f "$_SD_BAK" ]] || ERROR_EXIT "ssrm_diag: baksmali not found at $_SD_BAK"

# 1) file listings (names only) in every partition, stock and base
for _P in system vendor product system_ext odm; do
    for _W in stock main; do
        _R=$(GET_PARTITION_PATH "$_P" "$_W" 2>/dev/null) || continue
        [[ -d "$_R" ]] || continue
        ( cd "$_R" && find . \( -iname '*ssrm*' -o -iname '*siop*' -o -iname '*freecess*' \
            -o -iname '*thermal*' -o -iname '*sdhms*' -o -iname '*devicehealth*' -o -iname '*perfmond*' \) 2>/dev/null ) \
            | sort > "$_SD_OUT/listing_${_W}_${_P}.txt"
    done
done

# 2) floating feature entries that mention siop/ssrm/freecess/memory/perf, stock vs base
for _R in "stock:$_SD_STOCK" "base:$_SD_WS"; do
    _N="${_R%%:*}"; _D="${_R#*:}"
    [[ -f "$_D/etc/floating_feature.xml" ]] \
        && grep -iE 'siop|ssrm|freecess|thermal|perf|lmk|memory|ram' "$_D/etc/floating_feature.xml" \
            > "$_SD_OUT/ff_${_N}.txt" 2>/dev/null
done

# 3) ssrm.jar: disassemble, list every config path it reads, keep ProcessRestrictionManager
_SD_SMALI() {
    local _jar="$1" _out="$2"
    [[ -f "$_jar" ]] || { echo "missing: $_jar" >> "$_SD_OUT/notes.txt"; return 1; }
    mkdir -p "$_out"
    java -jar "$_SD_BAK" d -a 35 -j "${USABLE_THREADS:-4}" --ac false --di false -l -o "$_out" "$_jar" >/dev/null 2>&1 \
        || { LOG_WARN "ssrm_diag: baksmali failed for $_jar"; return 1; }
}

for _R in "stock:$_SD_STOCK" "base:$_SD_WS"; do
    _N="${_R%%:*}"; _D="${_R#*:}"
    _SD_SMALI "$_D/framework/ssrm.jar" "$_SD_TMP/$_N" || continue
    grep -rhoE '"/[A-Za-z0-9_./-]*(etc|efs|data|sys|proc|vendor|system)[A-Za-z0-9_./-]*"' "$_SD_TMP/$_N" \
        | sort -u > "$_SD_OUT/ssrm_paths_${_N}.txt"
    mkdir -p "$_SD_OUT/prm_${_N}"
    find "$_SD_TMP/$_N" -name 'ProcessRestrictionManager*.smali' -exec cp {} "$_SD_OUT/prm_${_N}/" \;
done

ls -l "$_SD_OUT" > "$_SD_OUT/ls.txt" 2>&1 || true
rm -rf "$_SD_TMP"

LOG_END "ssrm_diag done"
ERROR_EXIT "ssrm_diag: diagnostics only, stopping on purpose (run with upload_cloud OFF)"
