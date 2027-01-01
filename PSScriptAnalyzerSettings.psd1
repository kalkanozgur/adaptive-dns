@{
    Severity     = @('Error', 'Warning')
    # Internal functions behind an explicit install; ShouldProcess would add nothing there.
    ExcludeRules = @('PSUseShouldProcessForStateChangingFunctions')
}
