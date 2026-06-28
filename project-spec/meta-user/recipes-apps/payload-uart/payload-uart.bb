SUMMARY = "Payload UART daemon"
SECTION = "PETALINUX/apps"
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

SRC_URI = " \
    file://Makefile \
    file://payload-uart.c \
    file://payload_common.c \
    file://payload_common.h \
    file://protocol.c \
    file://protocol.h \
    file://frame_store.c \
    file://frame_store.h \
    file://process_frame.c \
    file://process_frame.h \
    file://backend_dummy.c \
    file://backend_dummy.h \
    file://backend_pl.c \
    file://backend_pl.h \
    file://result_store.c \
    file://result_store.h \
    file://crc32.c \
    file://crc32.h \
    file://payload-uart.service \
"

S = "${WORKDIR}"

inherit systemd

SYSTEMD_PACKAGES = "${PN}"
SYSTEMD_SERVICE:${PN} = "payload-uart.service"
SYSTEMD_AUTO_ENABLE:${PN} = "enable"

# Keep the installed binary name compatible with your existing service.
# The structured source Makefile defaults to APP=payload-uart, so we override it here.
PAYLOAD_UART_APP = "payload-uart-daemon"

# Add this later when backend_pl.c is implemented and you want to switch
# from the placeholder backend to the real PL/SNN backend:
# TARGET_CFLAGS += " -DUSE_PL_BACKEND"

do_compile() {
    oe_runmake \
        APP="${PAYLOAD_UART_APP}" \
        CC="${CC}" \
        CFLAGS="${CFLAGS} -std=c11 -D_DEFAULT_SOURCE" \
        LDFLAGS="${LDFLAGS}"
}

do_install() {
    oe_runmake \
        APP="${PAYLOAD_UART_APP}" \
        DESTDIR="${D}" \
        install

    install -d ${D}${systemd_system_unitdir}
    install -m 0644 ${WORKDIR}/payload-uart.service ${D}${systemd_system_unitdir}/payload-uart.service
}

FILES:${PN} += " \
    ${bindir}/${PAYLOAD_UART_APP} \
    ${systemd_system_unitdir}/payload-uart.service \
"
