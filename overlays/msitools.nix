# msitools 0.106's test suite is broken.
_final: prev: {
  msitools = prev.msitools.overrideAttrs (_old: {
    doCheck = false;
  });
}
