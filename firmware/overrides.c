/* Firmware overrides for the CP/M core.
 *
 * get_rtc: as DeMiSTify's version (PCF2123 on the RTC chip select, registers 2-8),
 * but waits after selecting the chip. On the Chameleon V1 the RTC chip select goes
 * out through the CPLD multiplexer once per multiplexer cycle, while the SPI clock
 * and data go out several times per cycle, so the first bit could otherwise be
 * clocked before the chip sees its select.
 */

#include "spi.h"
#include "minfat.h"

static void rtc_settle(void)
{
	volatile int i;
	for (i = 0; i < 200; ++i)
		;
}

char *get_rtc()
{
	register volatile int *spiptr = &HW_SPI(HW_SPI_DATA);
	char *ptr = (char *)sector_buffer;
	int t;
	EnableRTC();
	rtc_settle();
	*spiptr = 0x92;	/* read, subaddress 001, from register 2 (seconds) */
	*spiptr = 0xff; *ptr++ = *spiptr;	/* seconds */
	*spiptr = 0xff; *ptr++ = *spiptr;	/* minutes */
	*spiptr = 0xff; *ptr++ = *spiptr;	/* hours */
	*spiptr = 0xff; *ptr++ = *spiptr;	/* day */
	*spiptr = 0xff; t = *spiptr;		/* weekday */
	*spiptr = 0xff; *ptr++ = *spiptr;	/* month */
	*spiptr = 0xff; *ptr++ = *spiptr;	/* year */
	*ptr++ = t;
	rtc_settle();
	DisableRTC();
	*ptr++ = 0;
	return (char *)sector_buffer;
}
