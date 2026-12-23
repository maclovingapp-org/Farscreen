# Test-only patch for FreeRDP's sample server: when SFREERDP_SAM_FILE is set, offer Network Level
# Authentication (NTLM against that SAM file) so Farscreen's NLA path can be tested without Windows.
import sys
path = sys.argv[1]
s = open(path).read()
old = """	if (!freerdp_settings_set_bool(settings, FreeRDP_NlaSecurity, FALSE))
		goto fail;"""
new = """	if (getenv("SFREERDP_SAM_FILE"))
	{
		if (!freerdp_settings_set_bool(settings, FreeRDP_NlaSecurity, TRUE) ||
		    !freerdp_settings_set_string(settings, FreeRDP_NtlmSamFile, getenv("SFREERDP_SAM_FILE")) ||
		    !freerdp_settings_set_bool(settings, FreeRDP_RdpSecurity, FALSE))
			goto fail;
	}
	else if (!freerdp_settings_set_bool(settings, FreeRDP_NlaSecurity, FALSE))
		goto fail;"""
if "SFREERDP_SAM_FILE" not in s:
    assert old in s, "sample server source changed"
    s = s.replace(old, new)
    open(path, "w").write(s)

# Bind to the address in SFREERDP_BIND (127.0.0.1 in tests) instead of every interface.
s = open(path).read()
old_open = "started = instance->Open(instance, nullptr, (UINT16)port);"
if "SFREERDP_BIND" not in s:
    assert old_open in s, "sample server listener changed"
    s = s.replace(old_open, "started = instance->Open(instance, getenv(\"SFREERDP_BIND\"), (UINT16)port);")
    open(path, "w").write(s)
