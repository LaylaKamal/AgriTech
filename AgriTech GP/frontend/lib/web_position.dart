// Browser session storage. The desktop app does not use it.
import 'package:flutter/material.dart';

import 'web_position_stub.dart'
    if (dart.library.html) 'web_position_web.dart' as browser_position;

void prepareBrowserLocation({
  required void Function() onStart,
  required void Function(double latitude, double longitude) onFix,
  required void Function(String message) onError,
}) {
  browser_position.prepareBrowserLocation(onStart: onStart, onFix: onFix, onError: onError);
}

Widget? browserLocateButton() => browser_position.browserLocateButton();

void writeBrowserPlace(double latitude, double longitude, String place) {
  browser_position.writeBrowserPlace(latitude, longitude, place);
}

({double latitude, double longitude, String place})? readBrowserPlace() {
  return browser_position.readBrowserPlace();
}
