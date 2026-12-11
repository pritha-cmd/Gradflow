find_package(GTest REQUIRED)

add_executable(gf_tests tests/smoke_test.cpp)
target_link_libraries(gf_tests GTest::gtest_main)
add_test(NAME gf_tests COMMAND gf_tests)
