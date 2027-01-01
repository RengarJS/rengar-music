# just_audio_windows_plus 0.5.7 closes MediaPlayer synchronously on Flutter's
# platform thread. Patch a build-local copy, leaving the shared Pub cache alone.
set(audio_target just_audio_windows_plus_plugin)
get_target_property(audio_dir ${audio_target} SOURCE_DIR)
set(audio_build "${CMAKE_CURRENT_BINARY_DIR}/interrupt_audio_load")
set(audio_cpp just_audio_windows_plus_plugin.cpp)
configure_file("${audio_dir}/${audio_cpp}" "${audio_build}/${audio_cpp}" COPYONLY)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${audio_dir}/player.hpp")
file(READ "${audio_dir}/player.hpp" player_header)
string(REPLACE "CancelLoad(\"Player disposed\");"
  "const bool opening = !!pending_load_; CancelLoad(\"Player disposed\");"
  player_header "${player_header}")
# Only Dispose has an interrupted load. ResetNative keeps synchronous cleanup.
string(REPLACE "CompletePlay();\n    ReleaseNative();"
  "CompletePlay();\n    ReleaseNative(opening);"
  player_header "${player_header}")
string(REPLACE "void ReleaseNative() {" [=[
static winrt::fire_and_forget CloseInterrupted(Playback::MediaPlayer media) {
    try {
      co_await winrt::resume_background();
      media.Close();
    } catch (...) {}
  }

  void ReleaseNative(bool opening = false) {]=] player_header "${player_header}")
string(REPLACE "if (player_) { try { player_.Close(); } catch (...) {} }"
  "if (opening && player_) CloseInterrupted(player_); else if (player_) { try { player_.Close(); } catch (...) {} }"
  player_header "${player_header}")
if(NOT player_header MATCHES "ReleaseNative\\(opening\\)" OR
   NOT player_header MATCHES "CloseInterrupted\\(player_\\)")
  message(FATAL_ERROR "Review interrupted load handling for this just_audio_windows_plus version")
endif()
file(GENERATE OUTPUT "${audio_build}/player.hpp" CONTENT "${player_header}")
target_include_directories(${audio_target} PRIVATE "${audio_dir}")
set_property(TARGET ${audio_target} PROPERTY SOURCES "${audio_build}/${audio_cpp}")
