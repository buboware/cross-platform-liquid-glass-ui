cmake_minimum_required(VERSION 3.16)
project(PrismGlassCpp VERSION 2.4.0 LANGUAGES CXX)

add_library(prismglass_cpp INTERFACE)
target_include_directories(prismglass_cpp INTERFACE
    $<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>
    $<INSTALL_INTERFACE:include>
)
target_compile_features(prismglass_cpp INTERFACE cxx_std_17)
target_link_libraries(prismglass_cpp INTERFACE prismglass)

if(PRISM_BUILD_TESTS)
    add_executable(prism_test_cpp tests/test_cpp.cpp)
    target_link_libraries(prism_test_cpp PRIVATE prismglass_cpp)
    add_test(NAME cpp_wrapper_tests COMMAND prism_test_cpp)
endif()
