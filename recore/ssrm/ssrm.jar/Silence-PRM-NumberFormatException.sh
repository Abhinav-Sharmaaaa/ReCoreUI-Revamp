# ProcessRestrictionManager.<init> reads /dev/freezer/abnormal/tasks and parseInt()s every line. On this kernel
# the content is not a list of PIDs, so every boot logs a caught NumberFormatException stack trace
# ("at ...ProcessRestrictionManager.<init>(ProcessRestrictionManager.java:68)"). It is harmless (the exception is
# caught and the constructor finishes normally), so only drop the printStackTrace() call in the catch block.
# The call is replaced by an equally harmless Object.hashCode() so it works whatever register holds the exception.
_PRM=$(find . -type f -path "*com/android/server/ssrm/ProcessRestrictionManager.smali" | head -n 1)

if [[ -z "$_PRM" ]]; then
    LOG_WARN "ProcessRestrictionManager.smali not found, skipping ssrm log-noise fix"
elif grep -q 'Ljava/lang/NumberFormatException;->printStackTrace()V' "$_PRM"; then
    sed -i 's|Ljava/lang/NumberFormatException;->printStackTrace()V|Ljava/lang/Object;->hashCode()I|' "$_PRM"
    LOG_INFO "Silenced ProcessRestrictionManager NumberFormatException stack trace"
else
    LOG_INFO "ProcessRestrictionManager: printStackTrace call not present, nothing to patch"
fi
true
