# Local flutter_js adaptation

This directory contains flutter_js 0.8.7 under its original MIT license. The iOS
plugin declaration is omitted because the search runtime uses its Dart FFI
JavaScriptCore implementation and does not call the legacy iOS method-channel
plugin. Other platform declarations are retained. This permits iOS builds using
Flutter's Swift Package Manager without CocoaPods. Reassess this adaptation when
upgrading the upstream package or expanding platform support.
