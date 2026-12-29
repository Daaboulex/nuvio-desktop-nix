package com.nuvio.app

import java.io.PrintStream

private val link = Regex("""(?<!file)(:(?:\\?/){2})(?:[^\s"'<>/?#\\@]*@)?([^\s"'<>/?#\\]*)[^\s"'<>]*""")

internal class HostOnlyLinksStream(target: PrintStream) : PrintStream(target, true) {
    override fun print(text: String?) {
        super.print(text?.replace(link, "\$1\$2/..."))
    }
}
