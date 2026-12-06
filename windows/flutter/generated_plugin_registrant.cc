//
//  Generated file. Do not edit.
//

// clang-format off

#include "generated_plugin_registrant.h"

#include <audioplayers_windows/audioplayers_windows_plugin.h>
#include <just_audio_windows_plus/just_audio_windows_plus_plugin.h>
#include <quickjs_engine/quickjs_engine_plugin_c_api.h>

void RegisterPlugins(flutter::PluginRegistry* registry) {
  AudioplayersWindowsPluginRegisterWithRegistrar(
      registry->GetRegistrarForPlugin("AudioplayersWindowsPlugin"));
  JustAudioWindowsPlusPluginRegisterWithRegistrar(
      registry->GetRegistrarForPlugin("JustAudioWindowsPlusPlugin"));
  QuickjsEnginePluginCApiRegisterWithRegistrar(
      registry->GetRegistrarForPlugin("QuickjsEnginePluginCApi"));
}
