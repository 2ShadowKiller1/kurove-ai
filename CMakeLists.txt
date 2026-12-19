cmake_minimum_required(VERSION 3.21)
project(marea LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2 DBus Test)

# Everything but main.cpp, shared by the app and the tests, so each source
# compiles once and a new file in src/ needs no line here.
file(GLOB marea_sources CONFIGURE_DEPENDS src/*.cpp src/*.h)
list(REMOVE_ITEM marea_sources ${CMAKE_SOURCE_DIR}/src/main.cpp)
add_library(marea_core STATIC ${marea_sources})
target_include_directories(marea_core PUBLIC src)
target_link_libraries(marea_core PUBLIC
  Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickControls2 Qt6::DBus)
target_compile_options(marea_core PUBLIC -Wall -Wextra)

include(GNUInstallDirs)
target_compile_definitions(marea_core PUBLIC
  MAREA_SOURCE_CORE_SCRIPT="${CMAKE_SOURCE_DIR}/plugin/marea_core.py"
  MAREA_INSTALL_CORE_SCRIPT="${CMAKE_INSTALL_PREFIX}/${CMAKE_INSTALL_DATADIR}/marea/marea_core.py")

add_executable(marea src/main.cpp src/resources.qrc)
target_link_libraries(marea PRIVATE marea_core)

# The tests load the real Main.qml, so they carry the resources too.
enable_testing()
add_executable(marea_tests tests/marea_tests.cpp src/resources.qrc)
target_link_libraries(marea_tests PRIVATE marea_core Qt6::Test)
add_test(NAME marea_tests COMMAND marea_tests)
set_tests_properties(marea_tests PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)

# `cmake --install build --prefix ~/.local` puts the app in the launcher
# before it is packaged; a package installs the same files under /usr.
install(TARGETS marea RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES plugin/marea_core.py plugin/marea_connectors.py DESTINATION ${CMAKE_INSTALL_DATADIR}/marea)
install(FILES share/marea.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES share/marea.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps)
install(FILES LICENSE DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/marea)
