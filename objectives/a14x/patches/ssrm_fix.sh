LOG_BEGIN "SSRM: ignore empty freezer tasks file"

SSRM_FIX=/tmp/Fix-SSRM-Empty-Tasks.sh

cat > "$SSRM_FIX" <<'FIXEOF'
F=$(find . -name 'ProcessRestrictionManager.smali' | head -n 1)
[ -z "$F" ] && { echo "ssrm fix: ProcessRestrictionManager.smali not found"; exit 1; }

perl -0777 -i -pe '
  my $n = s{(invoke-static \{[^}]*\}, Lcom/android/server/ssrm/SSRMUtil;->readSysfsMultipleLines\(Ljava/lang/String;Ljava/lang/String;\)Ljava/lang/String;\s+move-result-object (\S+))}{$1\n    invoke-static {$2}, Lcom/android/server/ssrm/ProcessRestrictionManager;->rcClean(Ljava/lang/String;)Ljava/lang/String;\n    move-result-object $2}g;
  die "ssrm fix: pattern not found\n" if $n < 1;
' "$F" || exit 1

cat >> "$F" <<'SMEOF'

.method private static rcClean(Ljava/lang/String;)Ljava/lang/String;
    .locals 1

    if-nez p0, :cond_nn

    const/4 v0, 0x0

    return-object v0

    :cond_nn
    invoke-virtual {p0}, Ljava/lang/String;->trim()Ljava/lang/String;

    move-result-object v0

    invoke-virtual {v0}, Ljava/lang/String;->isEmpty()Z

    move-result v0

    if-eqz v0, :cond_ok

    const/4 v0, 0x0

    return-object v0

    :cond_ok
    return-object p0
.end method
SMEOF

echo "ssrm fix: ProcessRestrictionManager patched ($F)"
FIXEOF

ADD_PATCH "ssrm.jar" "$SSRM_FIX"

LOG_END