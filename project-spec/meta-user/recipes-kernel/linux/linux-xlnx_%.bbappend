FILESEXTRAPATHS:prepend := "${THISDIR}/${PN}:"

SRC_URI:append = " file://bsp.cfg"

#FILESEXTRAPATHS:prepend := "${THISDIR}/${PN}:"

#SRC_URI:append = " file://bsp.cfg \
#        file://0001-spi-spi-cadence-Switch-to-spi_controller-structure.patch \
#        file://0002-spi-spi-cadence-Add-support-for-Slave-mode.patch \
#        file://0003-spi-spi-cadence-Avoid-read-of-RX-FIFO-before-its-rea.patch \
#        file://0004-spi-spi-cadence-Only-overlap-FIFO-transactions-in-sl.patch \
#        file://0005-spi-spi-cadence-Interleave-write-of-TX-and-read-of-R.patch \
#        file://0006-spi-spi-cadence-Add-missing-kernel-doc-for-clk_rate-.patch"
