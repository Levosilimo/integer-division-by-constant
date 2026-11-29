set(RB_SRC_DIR "${CMAKE_CURRENT_LIST_DIR}/../../..")
# The same stamp the POSIX runner writes, from the same program. It is not a digest of five files as
# text: three measured inputs live outside them (the divisor table in params.h, the constants in
# measure.h, every RB_HAVE_* in refbench.h) and a text hash cannot see a reordered printf field. So the
# stamp is computed by tools/core_stamp.py, which the host build also calls, and the board and the host
# cannot drift apart by reimplementing it - the previous version did reimplement it here in CMake, which
# is two owners of one quantity even when both are right.
find_package(Python3 REQUIRED COMPONENTS Interpreter)
execute_process(
    COMMAND "${Python3_EXECUTABLE}" "${RB_SRC_DIR}/../tools/core_stamp.py" "${RB_SRC_DIR}"
    OUTPUT_VARIABLE RB_CORE_SHA
    OUTPUT_STRIP_TRAILING_WHITESPACE
    RESULT_VARIABLE RB_CORE_SHA_RC)
if(NOT RB_CORE_SHA_RC EQUAL 0 OR RB_CORE_SHA STREQUAL "")
    message(FATAL_ERROR "core_stamp.py failed (rc=${RB_CORE_SHA_RC}); a build with no stamp is a capture no gate can identify")
endif()

foreach(f blocks.c measure.c clock.c emit.c select.c refbench.h params.h emit.h measure.h clock.h select.h
          common/events.c common/events.h common/divider_events.h hosts/esp32/main/host_esp.c)
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${RB_SRC_DIR}/${f}")
endforeach()

idf_component_register(
    SRCS "main.c" "${CMAKE_CURRENT_LIST_DIR}/../../../blocks.c"
         "${CMAKE_CURRENT_LIST_DIR}/../../../measure.c" "${CMAKE_CURRENT_LIST_DIR}/../../../clock.c"
         "${CMAKE_CURRENT_LIST_DIR}/../../../emit.c" "${CMAKE_CURRENT_LIST_DIR}/../../../select.c"
         "${CMAKE_CURRENT_LIST_DIR}/../host_esp.c"
    INCLUDE_DIRS "." "${CMAKE_CURRENT_LIST_DIR}/../../.."
    REQUIRES esp_system esp_hw_support)

if(CONFIG_IDF_TARGET STREQUAL "esp32s3")
    idf_component_optional_requires(PRIVATE perfmon)
endif()

if(CONFIG_IDF_TARGET STREQUAL "esp32s3")
    target_compile_definitions(${COMPONENT_LIB} PRIVATE
        RB_HAVE_64BIT_DIV=0 RB_VERIFY_STRIDE=65536
        RB_CLOCK=RB_CLOCK_ESP RB_ALT=RB_ALT_XTPERFMON RB_INST=RB_INST_NONE
        RB_CORE_SHA256="${RB_CORE_SHA}")
elseif(CONFIG_IDF_TARGET STREQUAL "esp32c3")
    target_compile_definitions(${COMPONENT_LIB} PRIVATE
        RB_HAVE_64BIT_DIV=0 RB_VERIFY_STRIDE=65536
        RB_CLOCK=RB_CLOCK_ESP RB_ALT=RB_ALT_NONE RB_INST=RB_INST_MPCER
        RB_CORE_SHA256="${RB_CORE_SHA}")
endif()
