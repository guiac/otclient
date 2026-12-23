# GDMOT.app para iOS: Info.plist, ícone e os arquivos do jogo (OTCLIENT_IOS_DATA, montados por tools/cliente-celular/ios.sh)
set(OTCLIENT_IOS_DATA "" CACHE PATH "Pasta com game_data/ e data.version")
if(NOT EXISTS "${OTCLIENT_IOS_DATA}/game_data/init.lua")
  message(FATAL_ERROR "OTCLIENT_IOS_DATA sem game_data/init.lua: use tools/cliente-celular/ios.sh")
endif()
set(GDMOT_VERSION_CODE "1" CACHE STRING "")
set(GDMOT_VERSION_NAME "0.1" CACHE STRING "")
configure_file("${CMAKE_SOURCE_DIR}/ios/Info.plist.in" "${CMAKE_CURRENT_BINARY_DIR}/ios/Info.plist" @ONLY)

set_target_properties(${PROJECT_NAME} PROPERTIES
  OUTPUT_NAME "GDMOT"
  MACOSX_BUNDLE TRUE
  MACOSX_BUNDLE_INFO_PLIST "${CMAKE_CURRENT_BINARY_DIR}/ios/Info.plist"
  XCODE_ATTRIBUTE_PRODUCT_BUNDLE_IDENTIFIER "br.com.gdmot.app"
  XCODE_ATTRIBUTE_TARGETED_DEVICE_FAMILY "1,2"
  XCODE_ATTRIBUTE_ENABLE_BITCODE "NO"
)
target_include_directories(${PROJECT_NAME} PRIVATE ${CMAKE_SOURCE_DIR}/src)

# no iPhone os recursos ficam na raiz do .app; no Catalyst, em Contents/Resources
set(_res "$<TARGET_BUNDLE_CONTENT_DIR:${PROJECT_NAME}>")
if(NOT IOS)
  string(APPEND _res "/Resources")
endif()
add_custom_command(TARGET ${PROJECT_NAME} POST_BUILD
  COMMAND ${CMAKE_COMMAND} -E make_directory "${_res}"
  COMMAND rsync -a --delete "${OTCLIENT_IOS_DATA}/game_data/" "${_res}/game_data/"
  COMMAND ${CMAKE_COMMAND} -E copy "${OTCLIENT_IOS_DATA}/data.version" "${_res}/data.version"
  COMMAND ${CMAKE_COMMAND} -E copy_directory "${CMAKE_SOURCE_DIR}/ios/icones" "${_res}"
  VERBATIM)
