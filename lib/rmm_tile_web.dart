import 'package:flutter/material.dart';

// The browser handles its own user agent, referrer and HTTP cache.
Widget mapTile(String url, Widget fallback) => Image.network(
  url,
  width: 256,
  height: 256,
  fit: BoxFit.fill,
  excludeFromSemantics: true,
  errorBuilder: (_, _, _) => fallback,
);
