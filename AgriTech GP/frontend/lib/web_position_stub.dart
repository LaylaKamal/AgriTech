// Desktop and mobile: session storage is not used.
import 'package:flutter/material.dart';

void prepareBrowserLocation({
  required void Function() onStart,
  required void Function(double latitude, double longitude) onFix,
  required void Function(String message) onError,
}) {}

Widget? browserLocateButton() => null;

void writeBrowserPlace(double latitude, double longitude, String place) {}

({double latitude, double longitude, String place})? readBrowserPlace() => null;
