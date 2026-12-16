package com.vyse.vyse_tv

import androidx.core.content.FileProvider

// Its own subclass so it never clashes with a FileProvider some plugin declares.
class UpdateFileProvider : FileProvider()
