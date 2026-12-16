# MOD_NAME="TEST secsettings_decode_diag: decode + rebuild SecSettings.apk resources and keep the apktool errors"

# Read-only. The normal build hides apktool output (> /dev/null 2>&1), so "Decompile failed" has no reason.
# This runs the same decode with the output captured, tries two variants, then tries a rebuild, and
# writes everything to /tmp/test_artifacts (attached to the run), then stops the build on purpose.

LOG_BEGIN "TEST secsettings_decode_diag"

_DD_OUT=/tmp/test_artifacts
_DD_TMP=$(mktemp -d)
mkdir -p "$_DD_OUT"
_DD_SUM="$_DD_OUT/summary.txt"; : > "$_DD_SUM"

_DD_SDK=$(INSTALL_FRAMEWORK) || true
_DD_APK=$(FIND_TARGET "SecSettings.apk") || ERROR_EXIT "SecSettings.apk not found"
_DD_JAR="$PREBUILTS/apktool/apktool.jar"

{
    echo "apk: $_DD_APK ($(stat -c %s "$_DD_APK") bytes)"
    echo "sdk: $_DD_SDK   framework dir: $FRAMEWORK_DIR"
    echo "apktool: $(java -jar "$_DD_JAR" --version 2>&1 | head -n 1)"
    echo "java: $(java -version 2>&1 | head -n 1)"
    echo "free disk: $(df -h . | tail -n 1)"
    echo "free mem: $(free -m | sed -n 2p)"
    echo "installed frameworks:"; ls -l "$FRAMEWORK_DIR" 2>&1
} >> "$_DD_SUM"

_DD_RUN() {   # name, then apktool args
    local _N="$1"; shift
    local _S=$SECONDS
    java -Xmx3g -jar "$_DD_JAR" "$@" > "$_DD_OUT/${_N}_stdout.txt" 2> "$_DD_OUT/${_N}_stderr.txt"
    local _RC=$?
    echo "$_N: exit=$_RC time=$((SECONDS - _S))s" >> "$_DD_SUM"
    return $_RC
}

# 1) exactly like DECOMPILE does for a resource-decoded APK
rm -rf "$_DD_TMP/a"
_DD_RUN decode_normal d --no-debug-info -f -o "$_DD_TMP/a" -p "$FRAMEWORK_DIR" -t "$_DD_SDK" "$_DD_APK"
_DD_OK=$?

# 2) same, but keep broken resources instead of failing
if [[ $_DD_OK -ne 0 ]]; then
    rm -rf "$_DD_TMP/b"
    _DD_RUN decode_keep_broken d --no-debug-info -k -f -o "$_DD_TMP/b" -p "$FRAMEWORK_DIR" -t "$_DD_SDK" "$_DD_APK"
    # 3) baseline: without resources (what works today)
    rm -rf "$_DD_TMP/c"
    _DD_RUN decode_no_res d --no-debug-info -r -f -o "$_DD_TMP/c" -p "$FRAMEWORK_DIR" -t "$_DD_SDK" "$_DD_APK"
fi

# 4) if a decode worked, try rebuilding it (this is where aapt2 errors show up)
for _V in a b; do
    if [[ -d "$_DD_TMP/$_V/res" ]]; then
        _DD_RUN rebuild_$_V b -f -o "$_DD_TMP/rebuilt_$_V.apk" -p "$FRAMEWORK_DIR" "$_DD_TMP/$_V"
        ls -l "$_DD_TMP/rebuilt_$_V.apk" >> "$_DD_SUM" 2>&1
        break
    fi
done

# keep the first lines of the decoded display xml as proof the decode produced usable xml
[[ -f "$_DD_TMP/a/res/xml/sec_display_settings.xml" ]] && head -n 25 "$_DD_TMP/a/res/xml/sec_display_settings.xml" > "$_DD_OUT/decoded_sec_display_settings_head.xml"

for _F in "$_DD_OUT"/*_stderr.txt; do
    echo "--- last 15 lines of $(basename "$_F")" >> "$_DD_SUM"; tail -n 15 "$_F" >> "$_DD_SUM"
done

rm -rf "$_DD_TMP"
LOG_END "secsettings_decode_diag done"
ERROR_EXIT "secsettings_decode_diag: diagnostics only, stopping on purpose (run with upload_cloud OFF)"
