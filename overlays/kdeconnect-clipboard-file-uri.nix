# KDE Connect's connection handshake serialises non-text clipboard content
# (such as the file URL left behind after receiving a clipboard.file transfer)
# into the string `content` field of `kdeconnect.clipboard.connect`. The peer
# then pastes it as text, replacing its clipboard with an unusable remote
# file:// URI.
#
# Only send text in the handshake, and ignore local file URLs arriving in it
# from unpatched peers. Remove when fixed upstream.
_final: prev:
let
  clipboardFileUriPatch = prev.writeText "kdeconnect-clipboard-file-uri.patch" (
    builtins.concatStringsSep "\n" [
      "--- a/plugins/clipboard/clipboardplugin.cpp"
      "+++ b/plugins/clipboard/clipboardplugin.cpp"
      "@@ -145,9 +145,12 @@"
      "         return;"
      "     }"
      " "
      "+    const QVariant currentContent = ClipboardListener::instance()->currentContent();"
      "     NetworkPacket np(PACKET_TYPE_CLIPBOARD_CONNECT,"
      "-                     {{QStringLiteral(\"content\"), ClipboardListener::instance()->currentContent()},"
      "-                      {QStringLiteral(\"timestamp\"), ClipboardListener::instance()->updateTimestamp()}});"
      "+                     {{QStringLiteral(\"timestamp\"), ClipboardListener::instance()->updateTimestamp()}});"
      "+    if (currentContent.typeId() == QMetaType::QString) {"
      "+        np.set(QStringLiteral(\"content\"), currentContent.toString());"
      "+    }"
      "     sendPacket(np);"
      " }"
      " "
      "@@ -194,7 +197,11 @@"
      "         }"
      " "
      "         if (np.has(QStringLiteral(\"content\"))) {"
      "-            ClipboardListener::instance()->setText(content);"
      "+            if (QUrl(content).isLocalFile()) {"
      "+                qCWarning(KDECONNECT_PLUGIN_CLIPBOARD) << \"Ignoring file URL in clipboard connect packet\";"
      "+            } else {"
      "+                ClipboardListener::instance()->setText(content);"
      "+            }"
      "         }"
      "     }"
      " }"
    ]
    + "\n"
  );
in
{
  kdePackages = prev.kdePackages.overrideScope (
    _kdeFinal: kdePrev: {
      kdeconnect-kde = kdePrev.kdeconnect-kde.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [ clipboardFileUriPatch ];
      });
    }
  );
}
