# Workaround script mode inability to pass-in lists
string(REPLACE "|" ";" PATCH_FILES ${PATCHES})

# A dependency fetched as an archive is no repository of its own: git must not take the one around it (git apply
# would skip every path, as outside it, and succeed; git reset and clean below would act on it)
get_filename_component(_patch_parent_dir "${CMAKE_SOURCE_DIR}" DIRECTORY)
set(ENV{GIT_CEILING_DIRECTORIES} "${_patch_parent_dir}")

set(DO_PATCH OFF)
set(PATCH_FILE ${CMAKE_SOURCE_DIR}/.patched)

if (EXISTS "${PATCH_FILE}")
    file(READ "${PATCH_FILE}" PATCHED_ID)
    if (NOT PATCHED_ID STREQUAL PATCH_ID)
        set(DO_PATCH ON)

        message(WARNING "Already patched previous version: ${PATCHED_ID}. Cleaning up.")
        execute_process(
            COMMAND ${GIT_EXECUTABLE} clean -d  -fx
            OUTPUT_VARIABLE CONSOLE_OUTPUT
            ERROR_VARIABLE CONSOLE_OUTPUT
        )

        message(STATUS "${CONSOLE_OUTPUT}")
    endif()
else()
    set(DO_PATCH ON)
endif()

if (NOT DO_PATCH)
    message(STATUS "Already patched!")
    return()
endif()

# execute_process(
    # COMMAND ${GIT_EXECUTABLE} status
    # OUTPUT_VARIABLE CONSOLE_OUTPUT
    # ERROR_VARIABLE CONSOLE_OUTPUT
# )
# message(STATUS "STATUS: ${CONSOLE_OUTPUT}")

execute_process(
    COMMAND ${GIT_EXECUTABLE} apply --ignore-whitespace --whitespace=fix
                                    ${PATCH_FILES}
    COMMAND_ECHO STDOUT
    OUTPUT_VARIABLE CONSOLE_OUTPUT
    ERROR_VARIABLE CONSOLE_OUTPUT
    RESULT_VARIABLE PATCHING_ERROR
)

if (PATCHING_ERROR)
    # reset working changes
    execute_process(
        COMMAND ${GIT_EXECUTABLE} reset --hard --quiet
        COMMAND_ECHO STDOUT
        OUTPUT_VARIABLE RESET_OUTPUT
        ERROR_VARIABLE RESET_ERROR
        RESULT_VARIABLE RESET_ERROR
    )

    message(FATAL_ERROR "Failed to patch files with error ${PATCHING_ERROR}: ${CONSOLE_OUTPUT}")
else()
    file(WRITE ${PATCH_FILE} "${PATCH_ID}")
endif()
