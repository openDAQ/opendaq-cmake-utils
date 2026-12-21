include(FetchContent)

# the patches applied to the fetched OpenSSL, a directory per OpenSSL version, next to this file
set(opendaq_openssl_patches_dir ${CMAKE_CURRENT_LIST_DIR}/patches/openssl CACHE INTERNAL "")

#
# opendaq_complete_openssl_dependency()
#
# Provides OpenSSL to every later find_package(OpenSSL) of the configure run.
#
# With OPENDAQ_LINK_3RD_PARTY_LIBS_STATICALY (ON when not defined) and OPENDAQ_ALWAYS_FETCH_OPENSSL
# (its default is OPENDAQ_ALWAYS_FETCH_DEPENDENCIES) off, an installed OpenSSL
# >= OPENDAQ_OPENSSL_REQUIRED_VERSION is used when found. Otherwise the OpenSSL archive at
# OPENDAQ_OPENSSL_DOWNLOAD_URL is fetched, built as static libraries and installed into the build
# tree, and OPENSSL_ROOT_DIR points at it. This OpenSSL is linked statically even with
# OPENDAQ_LINK_3RD_PARTY_LIBS_STATICALY off. The tools the build needs and does not find are fetched
# as well: Perl and NASM on Windows.
#
# Only the first call of a configure run does anything, so every project that needs OpenSSL calls
# it, whether it is built alone or inside a super-build.
#
function(opendaq_complete_openssl_dependency)
    get_property(already_provided GLOBAL PROPERTY OPENDAQ_OPENSSL_PROVIDED)
    if (already_provided)
        return()
    endif()

    set(OPENDAQ_OPENSSL_REQUIRED_VERSION "1.1.1"
        CACHE STRING
        "Oldest installed OpenSSL accepted"
    )

    set(OPENDAQ_OPENSSL_VERSION "3.5.10"
        CACHE STRING
        "OpenSSL version built from source; change OPENDAQ_OPENSSL_DOWNLOAD_URL and its hash with it"
    )

    set(OPENDAQ_OPENSSL_DOWNLOAD_URL "https://github.com/openssl/openssl/releases/download/openssl-3.5.10/openssl-3.5.10.tar.gz"
        CACHE STRING
        "OpenSSL archive download URL"
    )

    set(OPENDAQ_OPENSSL_DOWNLOAD_URL_HASH "SHA256=809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03"
        CACHE STRING
        "OpenSSL archive download URL HASH"
    )

    set(OPENDAQ_OPENSSL_CONFIGURE_TARGET ""
        CACHE STRING
        "Target for OpenSSL's Configure script; empty picks one from the compiler and the platform"
    )

    set(OPENDAQ_OPENSSL_CONFIGURE_OPTIONS ""
        CACHE STRING
        "Extra arguments for OpenSSL's Configure script, e.g. no-legacy"
    )

    set(install_dir "${FETCHCONTENT_BASE_DIR}/openssl-install")

    option(OPENDAQ_ALWAYS_FETCH_OPENSSL
        "Ignore any installed OpenSSL and always build from source"
        ${OPENDAQ_ALWAYS_FETCH_DEPENDENCIES})

    # fallback to the default if the option is not defined, e.g. when building with installed opendaq
    if (NOT DEFINED OPENDAQ_LINK_3RD_PARTY_LIBS_STATICALY)
        set(OPENDAQ_LINK_3RD_PARTY_LIBS_STATICALY ON)
    endif()

    if (OPENDAQ_LINK_3RD_PARTY_LIBS_STATICALY)
        set(OPENDAQ_ALWAYS_FETCH_OPENSSL ON)
    endif()

    # an earlier configure of this tree may have pointed find_package(OpenSSL) at the built OpenSSL
    if (NOT OPENDAQ_ALWAYS_FETCH_OPENSSL AND "${OPENSSL_ROOT_DIR}" STREQUAL "${install_dir}")
        unset(OPENSSL_ROOT_DIR CACHE)
        unset(OPENSSL_USE_STATIC_LIBS CACHE)
        _opendaq_openssl_forget_found_paths("")
    endif()

    file(GLOB patch_files "${opendaq_openssl_patches_dir}/${OPENDAQ_OPENSSL_VERSION}/*.patch")
    list(SORT patch_files)
    # patch.cmake applies the patches with git, which a project need not have looked for
    if (patch_files AND NOT GIT_EXECUTABLE)
        find_package(Git REQUIRED)
    endif()

    string(TIMESTAMP fetch_start "%s")
    opendaq_dependency(
        NAME                OpenSSL
        REQUIRED_VERSION    "${OPENDAQ_OPENSSL_REQUIRED_VERSION}"
        URL                 "${OPENDAQ_OPENSSL_DOWNLOAD_URL}"
        URL_HASH            "${OPENDAQ_OPENSSL_DOWNLOAD_URL_HASH}"
        PATCH_FILES         ${patch_files}
    )
    string(TIMESTAMP fetch_end "%s")

    if (OpenSSL_FOUND)
        message(STATUS "Using the installed OpenSSL ${OPENSSL_VERSION} at ${OPENSSL_INCLUDE_DIR}")
        set_property(GLOBAL PROPERTY OPENDAQ_OPENSSL_PROVIDED TRUE)
        return()
    endif()

    if (OPENDAQ_LINK_3RD_PARTY_LIBS_STATICALY)
        message(STATUS "Linking OpenSSL statically")
    else()
        message(STATUS "Linking OpenSSL statically: OpenSSL built from source is static only; "
                       "OPENDAQ_LINK_3RD_PARTY_LIBS_STATICALY=OFF applies to an installed OpenSSL")
    endif()

    FetchContent_GetProperties(OpenSSL SOURCE_DIR source_dir)

    _opendaq_openssl_configure_targets(targets)
    _opendaq_openssl_find_perl(perl)
    _opendaq_openssl_configure_arguments(configure_args)

    # what the installed OpenSSL was built from and with: a change rebuilds it
    set(build_key "${OPENDAQ_OPENSSL_DOWNLOAD_URL_HASH}|${targets}|${configure_args}|${CMAKE_CXX_COMPILER}")
    foreach(patch_file IN LISTS patch_files)
        file(SHA256 "${patch_file}" patch_hash)
        string(APPEND build_key "|${patch_hash}")
    endforeach()
    set(stamp_file "${install_dir}/opendaq-build.stamp")
    set(build_seconds 0)
    if (EXISTS "${stamp_file}")
        file(READ "${stamp_file}" stamped_key)
    endif()

    if (NOT "${stamped_key}" STREQUAL "${build_key}")
        set(build_root "${FETCHCONTENT_BASE_DIR}/openssl-build")
        file(REMOVE_RECURSE "${build_root}" "${install_dir}")

        string(TIMESTAMP build_start "%s")
        list(LENGTH targets targets_count)
        set(prefixes)
        foreach(target IN LISTS targets)
            if (targets_count EQUAL 1)
                set(prefix "${install_dir}")
            else()
                set(prefix "${build_root}/${target}-install")
            endif()
            _opendaq_openssl_build("${perl}" "${source_dir}" "${build_root}/${target}" "${prefix}" "${target}" "${configure_args}")
            list(APPEND prefixes "${prefix}")
        endforeach()

        if (targets_count GREATER 1)
            _opendaq_openssl_merge_architectures("${prefixes}" "${install_dir}")
        endif()

        file(WRITE "${stamp_file}" "${build_key}")
        string(TIMESTAMP build_end "%s")
        math(EXPR build_seconds "${build_end} - ${build_start}")
    endif()

    _opendaq_openssl_forget_found_paths("${install_dir}")
    set(OPENSSL_ROOT_DIR "${install_dir}" CACHE PATH "OpenSSL built by opendaq_complete_openssl_dependency()" FORCE)
    set(OPENSSL_USE_STATIC_LIBS ON CACHE BOOL "Link OpenSSL statically" FORCE)

    # With OPENSSL_USE_STATIC_LIBS, FindOpenSSL looks for .lib files only when MSVC is set. Clang with
    # an MSVC target does not set it, so FindOpenSSL looks for libcrypto.a there and finds nothing.
    # Give it the libraries through the cache variables of its branch for such compilers.
    # Every later find_package(OpenSSL) reuses them, as it does the paths it finds itself.
    _opendaq_openssl_msvc_abi(msvc_abi)
    if (msvc_abi AND NOT MSVC)
        set(LIB_EAY "${install_dir}/lib/libcrypto.lib" CACHE FILEPATH "OpenSSL crypto library" FORCE)
        set(SSL_EAY "${install_dir}/lib/libssl.lib" CACHE FILEPATH "OpenSSL SSL library" FORCE)
    endif()

    find_package(OpenSSL "${OPENDAQ_OPENSSL_VERSION}" EXACT REQUIRED)
    cmake_path(IS_PREFIX install_dir "${OPENSSL_INCLUDE_DIR}" found_ours)
    if (NOT found_ours)
        message(FATAL_ERROR "find_package(OpenSSL) found ${OPENSSL_INCLUDE_DIR} instead of the OpenSSL built in ${install_dir}")
    endif()

    math(EXPR fetch_seconds "${fetch_end} - ${fetch_start}")
    message(STATUS "OpenSSL ${OPENSSL_VERSION} (${targets}): fetched in ${fetch_seconds} s, built in ${build_seconds} s")

    set_property(GLOBAL PROPERTY OPENDAQ_OPENSSL_PROVIDED TRUE)
endfunction()

# Removes the cached results of an earlier find_package(OpenSSL) unless they are inside KEEP_PREFIX,
# so that the next one looks again; FindOpenSSL reuses any cached path it finds.
function(_opendaq_openssl_forget_found_paths KEEP_PREFIX)
    get_cmake_property(cache_variables CACHE_VARIABLES)
    foreach(variable IN LISTS cache_variables)
        if (variable MATCHES "^(OPENSSL_(INCLUDE_DIR|.*_LIBRARY.*)|LIB_EAY.*|SSL_EAY.*)$")
            set(path "${${variable}}")
            if (KEEP_PREFIX)
                cmake_path(IS_PREFIX KEEP_PREFIX "${path}" keep)
            else()
                set(keep FALSE)
            endif()
            if (NOT keep)
                unset(${variable} CACHE)
            endif()
        endif()
    endforeach()
endfunction()

# Whether the compiler builds for the MSVC ABI: MSVC itself, clang-cl, and clang or Intel icx with an
# MSVC target. OpenSSL is then built by the MSVC toolchain, whose static libraries all of them link.
function(_opendaq_openssl_msvc_abi OUT)
    if (MSVC OR (WIN32 AND CMAKE_CXX_SIMULATE_ID STREQUAL "MSVC"))
        set(${OUT} TRUE PARENT_SCOPE)
    else()
        set(${OUT} FALSE PARENT_SCOPE)
    endif()
endfunction()

# Whether a Linux build is for 32-bit x86. A 32-bit openDAQ build sets the processor to i386 and may
# pass -m32 only to the compilation, after the compiler checks, which then report 64-bit pointers.
function(_opendaq_openssl_linux_x86_32 OUT)
    string(TOLOWER "${CMAKE_SYSTEM_PROCESSOR}" processor)
    if (CMAKE_SYSTEM_NAME STREQUAL "Linux"
            AND (processor MATCHES "^(i.86|x86)$"
                 OR (processor MATCHES "^(x86_64|amd64)$" AND (CMAKE_SIZEOF_VOID_P EQUAL 4 OR OPENDAQ_FORCE_COMPILE_32BIT))))
        set(${OUT} TRUE PARENT_SCOPE)
    else()
        set(${OUT} FALSE PARENT_SCOPE)
    endif()
endfunction()

# Target architecture of a Windows build as vcvarsall.bat names it: x64, x86 or arm64. Compilers other
# than MSVC may not report CMAKE_CXX_COMPILER_ARCHITECTURE_ID, so the processor is the fallback.
function(_opendaq_openssl_windows_arch OUT)
    string(TOLOWER "${CMAKE_CXX_COMPILER_ARCHITECTURE_ID}" arch)
    if (NOT arch)
        string(TOLOWER "${CMAKE_SYSTEM_PROCESSOR}" arch)
    endif()
    if (arch MATCHES "^(arm64|aarch64)$")
        set(arch arm64)
    elseif (CMAKE_SIZEOF_VOID_P EQUAL 4 OR arch MATCHES "^(x86|i.86)$")
        set(arch x86)
    elseif (arch MATCHES "^(x64|x86_64|amd64)$")
        set(arch x64)
    endif()
    set(${OUT} "${arch}" PARENT_SCOPE)
endfunction()

# Configure targets for the compiler and the platform: one per architecture, so more than one only
# for a multi-architecture macOS build
function(_opendaq_openssl_configure_targets OUT_TARGETS)
    if (OPENDAQ_OPENSSL_CONFIGURE_TARGET)
        set(${OUT_TARGETS} "${OPENDAQ_OPENSSL_CONFIGURE_TARGET}" PARENT_SCOPE)
        return()
    endif()

    set(targets)
    _opendaq_openssl_msvc_abi(msvc_abi)
    if (msvc_abi)
        _opendaq_openssl_windows_arch(arch)
        if (arch STREQUAL "x64")
            set(targets VC-WIN64A)
        elseif (arch STREQUAL "x86")
            set(targets VC-WIN32)
        elseif (arch STREQUAL "arm64")
            set(targets VC-WIN64-ARM)
        endif()
    elseif (APPLE)
        set(archs ${CMAKE_OSX_ARCHITECTURES})
        if (NOT archs)
            set(archs ${CMAKE_SYSTEM_PROCESSOR})
        endif()
        foreach(arch IN LISTS archs)
            if (arch STREQUAL "x86_64")
                list(APPEND targets darwin64-x86_64-cc)
            elseif (arch STREQUAL "arm64")
                list(APPEND targets darwin64-arm64-cc)
            else()
                set(targets)
                break()
            endif()
        endforeach()
    elseif (CMAKE_SYSTEM_NAME STREQUAL "Linux")
        string(TOLOWER "${CMAKE_SYSTEM_PROCESSOR}" processor)
        _opendaq_openssl_linux_x86_32(x86_32)
        if (x86_32)
            set(targets linux-x86)
        elseif (processor MATCHES "^(x86_64|amd64)$")
            set(targets linux-x86_64)
        elseif (processor MATCHES "^(aarch64|arm64)$" AND CMAKE_SIZEOF_VOID_P EQUAL 8)
            set(targets linux-aarch64)
        elseif (processor MATCHES "^(arm|aarch64)")
            set(targets linux-armv4)
        elseif (CMAKE_SIZEOF_VOID_P EQUAL 8)
            set(targets linux-generic64)
        else()
            set(targets linux-generic32)
        endif()
    endif()

    if (NOT targets)
        message(FATAL_ERROR "No OpenSSL Configure target known for ${CMAKE_SYSTEM_NAME} ${CMAKE_SYSTEM_PROCESSOR} "
                            "with ${CMAKE_CXX_COMPILER_ID}: set OPENDAQ_OPENSSL_CONFIGURE_TARGET")
    endif()
    set(${OUT_TARGETS} "${targets}" PARENT_SCOPE)
endfunction()

# Configure arguments shared by every target
function(_opendaq_openssl_configure_arguments OUT_ARGS)
    # A static OpenSSL keeps its providers inside libcrypto and loads nothing at run time (no-module,
    # no-dso), so the module and engine folders it would otherwise take from the build tree are unused.
    set(args no-shared no-module no-dso no-tests)

    # The libraries read openssl.cnf from the configuration folder. Its default is in the install prefix,
    # a build folder that users without administrator rights may create on another machine: take the
    # standard folders OpenSSL uses without a prefix, which only administrators can write.
    _opendaq_openssl_msvc_abi(msvc_abi)
    if (msvc_abi)
        # turns on the TLS callback of the patch in patches/openssl: thread exit and process heap
        list(APPEND args -DOPENDAQ_OPENSSL_STATIC_WINDOWS)

        _opendaq_openssl_windows_arch(arch)
        if (arch STREQUAL "x86")
            list(APPEND args "--openssldir=C:/Program Files (x86)/Common Files/SSL")
        else()
            list(APPEND args "--openssldir=C:/Program Files/Common Files/SSL")
        endif()
    else()
        list(APPEND args --openssldir=/usr/local/ssl)
    endif()

    if (NOT msvc_abi)
        if (CMAKE_C_COMPILER)
            set(cc "${CMAKE_C_COMPILER}")
        elseif (CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
            # a project with only CXX enabled has no C compiler: take the one next to the C++ one
            string(REGEX REPLACE "g\\+\\+([^/]*)$" "gcc\\1" cc "${CMAKE_CXX_COMPILER}")
        elseif (CMAKE_CXX_COMPILER_ID MATCHES "Clang")
            string(REGEX REPLACE "clang\\+\\+([^/]*)$" "clang\\1" cc "${CMAKE_CXX_COMPILER}")
        endif()
        if (cc AND NOT cc STREQUAL CMAKE_CXX_COMPILER)
            list(APPEND args "CC=${cc}")
        endif()

        if (CMAKE_CROSSCOMPILING)
            list(APPEND args "AR=${CMAKE_AR}" "RANLIB=${CMAKE_RANLIB}")
        endif()

        # keeps OpenSSL out of the exported symbols of the libraries linking it, also on macOS, which
        # has no --exclude-libs
        list(APPEND args -fvisibility=hidden)

        _opendaq_openssl_linux_x86_32(x86_32)
        if (x86_32)
            list(APPEND args -m32)
        endif()

        if (CMAKE_SYSROOT)
            list(APPEND args "--sysroot=${CMAKE_SYSROOT}")
        endif()

        if (APPLE AND CMAKE_OSX_DEPLOYMENT_TARGET)
            list(APPEND args "-mmacosx-version-min=${CMAKE_OSX_DEPLOYMENT_TARGET}")
        endif()
    endif()

    separate_arguments(extra NATIVE_COMMAND "${OPENDAQ_OPENSSL_CONFIGURE_OPTIONS}")
    list(APPEND args ${extra})
    set(${OUT_ARGS} "${args}" PARENT_SCOPE)
endfunction()

# A Perl that can run OpenSSL's Configure, fetched on Windows when there is none
function(_opendaq_openssl_find_perl OUT_PERL)
    find_program(OPENDAQ_OPENSSL_PERL NAMES perl)

    if (WIN32 AND OPENDAQ_OPENSSL_PERL)
        # the MSYS Perl of Git for Windows writes POSIX paths the MSVC build cannot use
        execute_process(COMMAND "${OPENDAQ_OPENSSL_PERL}" -e "print $^O" OUTPUT_VARIABLE perl_os)
        if (NOT perl_os STREQUAL "MSWin32")
            message(STATUS "Ignoring ${OPENDAQ_OPENSSL_PERL}: it is a ${perl_os} Perl, the OpenSSL build needs a native one")
            unset(OPENDAQ_OPENSSL_PERL CACHE)
        endif()
    endif()

    if (WIN32 AND NOT OPENDAQ_OPENSSL_PERL)
        set(OPENDAQ_OPENSSL_PERL_DOWNLOAD_URL "https://github.com/StrawberryPerl/Perl-Dist-Strawberry/releases/download/SP_54231_64bit/strawberry-perl-5.42.3.1-64bit-portable.zip"
            CACHE STRING "Portable Strawberry Perl fetched for the OpenSSL build"
        )
        set(OPENDAQ_OPENSSL_PERL_DOWNLOAD_URL_HASH "SHA256=6a081a811781c30aca51dbc036afd93092af91e3297901f02c17043795a10690"
            CACHE STRING "Portable Strawberry Perl archive hash"
        )
        message(STATUS "Fetching Strawberry Perl for the OpenSSL build")
        _opendaq_openssl_fetch_tool(strawberry-perl "${OPENDAQ_OPENSSL_PERL_DOWNLOAD_URL}" "${OPENDAQ_OPENSSL_PERL_DOWNLOAD_URL_HASH}" perl_dir)
        set(OPENDAQ_OPENSSL_PERL "${perl_dir}/perl/bin/perl.exe" CACHE FILEPATH "Perl for the OpenSSL build" FORCE)
    endif()

    if (NOT OPENDAQ_OPENSSL_PERL)
        message(FATAL_ERROR "Building OpenSSL needs Perl, which was not found: install it or set OPENDAQ_OPENSSL_PERL")
    endif()

    # modules of OpenSSL's Configure and build scripts that minimal RHEL-based images lack
    set(modules IPC::Cmd Time::Piece FindBin File::Copy File::Path File::Glob File::Spec::Functions Getopt::Std POSIX Scalar::Util)
    set(missing)
    foreach(module IN LISTS modules)
        execute_process(COMMAND "${OPENDAQ_OPENSSL_PERL}" "-M${module}" -e 1 RESULT_VARIABLE result OUTPUT_QUIET ERROR_QUIET)
        if (NOT result EQUAL 0)
            list(APPEND missing ${module})
        endif()
    endforeach()
    if (missing)
        list(JOIN missing ", " missing)
        message(FATAL_ERROR "Building OpenSSL needs the Perl modules ${missing}, missing from ${OPENDAQ_OPENSSL_PERL} "
                            "(on RHEL-based systems: perl-IPC-Cmd, perl-Time-Piece)")
    endif()

    set(${OUT_PERL} "${OPENDAQ_OPENSSL_PERL}" PARENT_SCOPE)
endfunction()

# Fetches a tool archive into the shared externals folder and returns where it is unpacked
function(_opendaq_openssl_fetch_tool NAME URL URL_HASH OUT_DIR)
    opendaq_get_custom_fetch_content_params(${NAME} FC_PARAMS)
    FetchContent_Declare(${NAME}
        URL "${URL}"
        URL_HASH "${URL_HASH}"
        DOWNLOAD_EXTRACT_TIMESTAMP ON
        ${FC_PARAMS}
    )
    FetchContent_MakeAvailable(${NAME})
    FetchContent_GetProperties(${NAME} SOURCE_DIR dir)
    set(${OUT_DIR} "${dir}" PARENT_SCOPE)
endfunction()

# NASM for the assembly of the MSVC build, fetched when there is none
function(_opendaq_openssl_find_nasm OUT_DIR)
    find_program(OPENDAQ_OPENSSL_NASM NAMES nasm)
    if (NOT OPENDAQ_OPENSSL_NASM)
        set(OPENDAQ_OPENSSL_NASM_DOWNLOAD_URL "https://www.nasm.us/pub/nasm/releasebuilds/3.02/win64/nasm-3.02-win64.zip"
            CACHE STRING "NASM fetched for the OpenSSL build"
        )
        # nasm.us publishes no checksums: this hash is of the archive as downloaded on 2026-12-15
        set(OPENDAQ_OPENSSL_NASM_DOWNLOAD_URL_HASH "SHA256=161d0bfaff53c2f9e9f3e69fd0672323ebabafd1268976a5cec11be92a19aee7"
            CACHE STRING "NASM archive hash"
        )
        message(STATUS "Fetching NASM for the OpenSSL build")
        _opendaq_openssl_fetch_tool(nasm "${OPENDAQ_OPENSSL_NASM_DOWNLOAD_URL}" "${OPENDAQ_OPENSSL_NASM_DOWNLOAD_URL_HASH}" nasm_dir)
        set(OPENDAQ_OPENSSL_NASM "${nasm_dir}/nasm.exe" CACHE FILEPATH "NASM for the OpenSSL build" FORCE)
    endif()
    get_filename_component(dir "${OPENDAQ_OPENSSL_NASM}" DIRECTORY)
    set(${OUT_DIR} "${dir}" PARENT_SCOPE)
endfunction()

# vcvarsall.bat of the Visual Studio whose compiler CMake uses, or of the newest one with the C++ tools
# for a compiler that is not cl.exe, and its argument for the build's target architecture
function(_opendaq_openssl_vcvars OUT_SCRIPT OUT_ARCH)
    # cl.exe lives in <VS>/VC/Tools/MSVC/<version>/bin/Host<host>/<target>
    get_filename_component(dir "${CMAKE_CXX_COMPILER}" DIRECTORY)
    foreach(level RANGE 1 6)
        get_filename_component(dir "${dir}" DIRECTORY)
    endforeach()
    set(script "${dir}/Auxiliary/Build/vcvarsall.bat")

    if (NOT EXISTS "${script}")
        set(program_files_x86 "ProgramFiles(x86)")
        set(vswhere "$ENV{${program_files_x86}}/Microsoft Visual Studio/Installer/vswhere.exe")
        if (EXISTS "${vswhere}")
            execute_process(
                COMMAND "${vswhere}" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64
                        -find VC/Auxiliary/Build/vcvarsall.bat
                OUTPUT_VARIABLE found
                OUTPUT_STRIP_TRAILING_WHITESPACE
            )
            string(REGEX REPLACE "[\r\n].*" "" found "${found}")
            file(TO_CMAKE_PATH "${found}" script)
        endif()
    endif()

    if (NOT EXISTS "${script}")
        message(FATAL_ERROR "Cannot find vcvarsall.bat for ${CMAKE_CXX_COMPILER}: "
                            "configure from a Visual Studio developer prompt")
    endif()

    string(TOLOWER "${CMAKE_HOST_SYSTEM_PROCESSOR}" host)
    if (host STREQUAL "amd64")
        set(host x64)
    endif()
    _opendaq_openssl_windows_arch(target)
    if (host STREQUAL target)
        set(arch ${host})
    else()
        set(arch ${host}_${target})
    endif()

    set(${OUT_SCRIPT} "${script}" PARENT_SCOPE)
    set(${OUT_ARCH} "${arch}" PARENT_SCOPE)
endfunction()

function(_opendaq_openssl_run STEP LOG_DIR)
    set(log "${LOG_DIR}/opendaq-${STEP}.log")
    execute_process(COMMAND ${ARGN}
        WORKING_DIRECTORY "${LOG_DIR}"
        RESULT_VARIABLE result
        OUTPUT_FILE "${log}"
        ERROR_FILE "${log}"
    )
    if (NOT result EQUAL 0)
        # the end of the log, so that a CI log shows the cause without the build folder
        file(STRINGS "${log}" lines)
        list(LENGTH lines count)
        math(EXPR first "${count} - 40")
        if (first LESS 0)
            set(first 0)
        endif()
        list(SUBLIST lines ${first} -1 tail)
        list(JOIN tail "\n" tail)
        message(FATAL_ERROR "OpenSSL ${STEP} failed (${result}), see ${log}; its last lines:\n${tail}")
    endif()
endfunction()

# Configures, builds and installs the libraries and headers of one OpenSSL target, out of source
function(_opendaq_openssl_build PERL SOURCE_DIR BUILD_DIR PREFIX TARGET CONFIGURE_ARGS)
    file(MAKE_DIRECTORY "${BUILD_DIR}")
    message(STATUS "Building OpenSSL ${OPENDAQ_OPENSSL_VERSION} for ${TARGET} in ${BUILD_DIR}")

    _opendaq_openssl_msvc_abi(msvc_abi)
    if (msvc_abi)
        _opendaq_openssl_find_nasm(nasm_dir)
        get_filename_component(perl_dir "${PERL}" DIRECTORY)

        # nmake runs cmd commands, which take only native paths
        file(TO_NATIVE_PATH "${SOURCE_DIR}/Configure" configure_script)
        file(TO_NATIVE_PATH "${PREFIX}" native_prefix)
        set(quoted)
        foreach(argument IN ITEMS "${PERL}" "${configure_script}" ${TARGET} ${CONFIGURE_ARGS} "--prefix=${native_prefix}" --libdir=lib)
            string(APPEND quoted " \"${argument}\"")
        endforeach()

        # with the Visual Studio generators CMake runs without the compiler environment nmake needs,
        # and a developer prompt may be set up for another target architecture than the build's
        _opendaq_openssl_windows_arch(target_arch)
        string(TOLOWER "$ENV{VSCMD_ARG_TGT_ARCH}" environment_arch)
        set(environment "")
        if (NOT environment_arch STREQUAL target_arch)
            _opendaq_openssl_vcvars(vcvars vcvars_arch)
            file(TO_NATIVE_PATH "${vcvars}" vcvars)
            set(environment "call \"${vcvars}\" ${vcvars_arch} >nul || exit /b 1\n")
        endif()
        file(TO_NATIVE_PATH "${perl_dir}" perl_dir)
        file(TO_NATIVE_PATH "${nasm_dir}" nasm_dir)
        set(script "${BUILD_DIR}/opendaq-build.bat")
        # Configure takes the compiler and its flags from these variables when they are set, e.g. CC for
        # clang or icx, whose MSVC targets link this build; it is made by the MSVC tools of the environment
        set(compiler_variables CC CXX CPP CFLAGS CXXFLAGS CPPFLAGS LDFLAGS LDLIBS AR ARFLAGS AS ASFLAGS LD RC RCFLAGS
                               MT MTFLAGS CROSS_COMPILE)
        list(JOIN compiler_variables " " compiler_variables)
        file(WRITE "${script}"
            "@echo off\n"
            "${environment}"
            "for %%v in (${compiler_variables}) do set \"%%v=\"\n"
            "set PATH=${nasm_dir};${perl_dir};%PATH%\n"
            "${quoted} || exit /b 1\n"
            "nmake /nologo build_libs || exit /b 1\n"
            "nmake /nologo install_dev || exit /b 1\n"
        )
        _opendaq_openssl_run(build "${BUILD_DIR}" cmd /c "${script}")
    else()
        find_program(OPENDAQ_OPENSSL_MAKE NAMES gmake make)
        if (NOT OPENDAQ_OPENSSL_MAKE)
            message(FATAL_ERROR "Building OpenSSL needs make, which was not found: install it or set OPENDAQ_OPENSSL_MAKE")
        endif()
        cmake_host_system_information(RESULT jobs QUERY NUMBER_OF_LOGICAL_CORES)
        _opendaq_openssl_run(configure "${BUILD_DIR}"
            "${PERL}" "${SOURCE_DIR}/Configure" ${TARGET} ${CONFIGURE_ARGS} "--prefix=${PREFIX}" --libdir=lib)
        _opendaq_openssl_run(build "${BUILD_DIR}" "${OPENDAQ_OPENSSL_MAKE}" -j${jobs} build_libs)
        _opendaq_openssl_run(install "${BUILD_DIR}" "${OPENDAQ_OPENSSL_MAKE}" install_dev)
    endif()
endfunction()

# Joins the per-architecture builds of a multi-architecture macOS build into universal libraries
function(_opendaq_openssl_merge_architectures PREFIXES INSTALL_DIR)
    list(GET PREFIXES 0 first)
    file(COPY "${first}/include" DESTINATION "${INSTALL_DIR}")
    file(MAKE_DIRECTORY "${INSTALL_DIR}/lib")
    foreach(library libssl.a libcrypto.a)
        set(inputs)
        foreach(prefix IN LISTS PREFIXES)
            list(APPEND inputs "${prefix}/lib/${library}")
        endforeach()
        _opendaq_openssl_run(lipo "${INSTALL_DIR}" lipo -create ${inputs} -output "${INSTALL_DIR}/lib/${library}")
    endforeach()

    # the headers come from the first architecture; they must not differ between them
    foreach(prefix IN LISTS PREFIXES)
        file(READ "${prefix}/include/openssl/configuration.h" configuration)
        file(READ "${first}/include/openssl/configuration.h" first_configuration)
        if (NOT configuration STREQUAL first_configuration)
            message(FATAL_ERROR "OpenSSL's configuration.h differs between ${first} and ${prefix}")
        endif()
    endforeach()
endfunction()
