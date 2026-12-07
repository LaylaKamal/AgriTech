// Writes the place name into browser session storage.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

@JS('agriBindLocate')
external void agriBindLocate(web.HTMLElement button);

@JS('agriOnStart')
external set agriOnStart(JSFunction function);

@JS('agriOnPosition')
external set agriOnPosition(JSFunction function);

void prepareBrowserLocation({
  required void Function() onStart,
  required void Function(double latitude, double longitude) onFix,
  required void Function(String message) onError,
}) {
  agriOnStart = onStart.toJS;
  agriOnPosition = ((JSPromise<JSObject> pending) {
    pending.toDart.then((value) {
      final latitude = value.getProperty<JSNumber>('latitude'.toJS).toDartDouble;
      final longitude = value.getProperty<JSNumber>('longitude'.toJS).toDartDouble;
      onFix(latitude, longitude);
    }, onError: (Object error) {
      onError(error.toString());
    });
  }).toJS;
}

void writeBrowserPlace(double latitude, double longitude, String place) {
  final storage = web.window.sessionStorage;
  storage.setItem('agritech.latitude', latitude.toString());
  storage.setItem('agritech.longitude', longitude.toString());
  storage.setItem('agritech.place', place);
}

({double latitude, double longitude, String place})? readBrowserPlace() {
  final storage = web.window.sessionStorage;
  final latitude = double.tryParse(storage.getItem('agritech.latitude') ?? '');
  final longitude = double.tryParse(storage.getItem('agritech.longitude') ?? '');
  final place = storage.getItem('agritech.place') ?? '';
  if (latitude == null || longitude == null) return null;
  return (latitude: latitude, longitude: longitude, place: place);
}

Widget browserLocateButton() {
  return SizedBox(
    height: 48,
    width: double.infinity,
    child: HtmlElementView.fromTagName(
      tagName: 'button',
      onElementCreated: (element) {
        final button = element as web.HTMLButtonElement;
        button.type = 'button';
        button.textContent = 'Use current location';
        button.style
          ..width = '100%'
          ..height = '48px'
          ..border = '1px solid rgba(255,255,255,0.45)'
          ..borderRadius = '8px'
          ..backgroundColor = 'transparent'
          ..color = 'white'
          ..fontSize = '16px'
          ..cursor = 'pointer';
        agriBindLocate(button);
      },
    ),
  );
}
