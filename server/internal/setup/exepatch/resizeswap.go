package exepatch

// A new window size without a display reset. Every change of the window's size made the shipped client call
// IDirect3DDevice9::Reset. That rebuilds the whole display inside the graphics driver: measured on the lobby's Home
// screen, the picture stood still for 2.7 seconds each time, also for maximize and restore.
//
// Direct3D 9 can give a window another set of picture buffers (an additional swap chain) without touching the device.
// When only the size of a windowed picture changes, the cave at rw::graphics::Device::Reset's loop (0x00B90BF0) now
// does that. The game's own release and restore around the reset still run, so everything that depends on the size is
// made again as before. The chain is kept where RenderWare keeps the chain of any other window, the back buffer
// raster's +0x18, so Raster::Show presents it. The two places that go to the device directly follow it too: the black
// picture before a mode change, and the screenshot.
//
// Everything else takes the shipped way: full screen, VSync on or off, another color or depth format, a lost device,
// and any call that fails. The chain is let go before every real Reset (Direct3D refuses one while it lives), and the
// device gets its own back buffer back.
const (
	swapResetSite   = 0x00B90BF0 // mov eax, [0x01BD0090]: the reset loop's first instruction
	swapResetResume = 0x00B90BF5
	swapResetRetry  = 0x00B90C01 // the loop itself, with esi pushed, esi = 0: everything is released already
	swapRestore     = 0x00B90B70 // takes the current targets and makes the game's own again
	swapReleaseAll  = 0x00B90AF0
	swapReleaseSite = 0x00B90B64 // mov eax, [0x01BD0098]; test; je; jmp eax: the end of swapReleaseAll
	swapPresentSite = 0x0096C99B // mov ecx, [eax]; mov edx, [ecx+0x44]: Present after a clear to black
	swapPresentBack = 0x0096C9A0
	swapPresentDone = 0x0096C9AB
	swapCaptureSite = 0x00A6F06B // lea edx, [esp+0x18]; push edx: GetBackBuffer for a screenshot
	swapCaptureBack = 0x00A6F070
	swapCaptureDone = 0x00A6F07C

	d3dDevice       = 0x01BCE0E8 // IDirect3DDevice9*
	d3dParams       = 0x01BCE2EC // D3DPRESENT_PARAMETERS
	backBufferPtr   = 0x0145DD58 // rw::graphics::Raster*: +0x08 surface, +0x18 swap chain
	deviceLostFn    = 0x01BD0090
	deviceReleaseFn = 0x01BD0098
)

type swapCaves struct {
	code                             []byte
	reset, release, present, capture uint32 // offsets of the four entries
}

func resizeSwapCode() swapCaves {
	va, room, _ := dgxPieceAt("resizeswap")
	var c []byte
	labels := map[string]int{}
	type ref struct {
		at   int
		name string
	}
	var refs []ref
	emit := func(h string) { c = append(c, mustHex(h)...) }
	addr := func(op string, a uint32) { emit(op); c = append(c, le32(a)...) }
	to := func(op string, target uint32) { emit(op); c = append(c, le32(target-(va+uint32(len(c))+4))...) }
	label := func(n string) { labels[n] = len(c) }
	local := func(op, n string) { emit(op); refs = append(refs, ref{len(c), n}); c = append(c, 0, 0, 0, 0) }
	const je, jne, call, jmp = "0f84", "0f85", "e8", "e9"

	// 1) the reset loop's entry. [esp] = an interface, [esp+4] = a surface, [esp+8] = the device's own parameters
	label("reset")
	emit("565753" + "83ec40")                   // push esi; push edi; push ebx; sub esp, 0x40
	addr("8b35", d3dDevice)                     // mov esi, [device]
	emit("56" + "8b06" + "ff500c")              // TestCooperativeLevel()
	emit("85c0")                                //
	local(jne, "shipped")                       // lost: only a Reset helps
	emit("8bc4" + "50" + "6a00")                // &[esp], 0
	emit("56" + "8b06" + "ff5038")              // GetSwapChain
	emit("85c0")                                //
	local(jne, "shipped")                       //
	emit("8b3c24")                              // mov edi, [esp]
	emit("8d442408" + "50" + "57")              // &[esp+8]
	emit("8b07" + "ff5024")                     // GetPresentParameters
	emit("8bd8")                                // mov ebx, eax
	emit("57" + "8b07" + "ff5008")              // Release
	emit("85db")                                //
	local(jne, "shipped")                       //
	addr("bf", d3dParams)                       // mov edi, the wanted parameters
	emit("837c242801")                          // was windowed?
	local(jne, "shipped")                       //
	emit("837f2001")                            // stays windowed?
	local(jne, "shipped")                       //
	emit("8b4734" + "3b44243c")                 // the same presentation interval (VSync)?
	local(jne, "shipped")                       //
	emit("8b4728" + "3b442430")                 // the same depth format?
	local(jne, "shipped")                       //
	emit("8b4708" + "85c0")                     // the same color format, or "the desktop's"?
	local(je, "same")                           //
	emit("3b442410")                            //
	local(jne, "shipped")                       //
	label("same")                               //
	addr("a1", deviceLostFn)                    // as the shipped loop does first
	emit("85c0" + "7402" + "ffd0")              //
	to(call, swapReleaseAll)                    // also lets an earlier chain go
	emit("8bc4" + "50" + "57")                  // &[esp], the parameters
	emit("56" + "8b06" + "ff5034")              // CreateAdditionalSwapChain
	emit("85c0")                                //
	local(jne, "retry")                         //
	addr("8b1d", backBufferPtr)                 // mov ebx, the back buffer raster
	emit("8b0424" + "894318")                   // its chain
	emit("8d542404" + "52")                     // &[esp+4]
	emit("6a006a00")                            //
	emit("50" + "8b00" + "ff5014")              // chain->GetBackBuffer(0, MONO)
	emit("85c0")                                //
	local(jne, "drop")                          //
	emit("ff742404" + "6a00")                   //
	emit("56" + "8b06" + "ff9094000000")        // SetRenderTarget(0, surface)
	emit("8bd8")                                //
	emit("8b442404" + "50" + "8b00" + "ff5008") // surface->Release
	emit("85db")                                //
	local(jne, "drop")                          //
	emit("8d542404" + "6a00" + "52" + "6a00")   // no sharing, &[esp+4], keep the contents
	emit("ff7714" + "ff7710" + "ff7728")        // quality, multisample, depth format
	emit("ff7704" + "ff37")                     // height, width
	emit("56" + "8b06" + "ff5074")              // CreateDepthStencilSurface
	emit("85c0")                                //
	local(jne, "drop")                          //
	emit("ff742404")                            //
	emit("56" + "8b06" + "ff909c000000")        // SetDepthStencilSurface
	emit("8bd8")                                //
	emit("8b442404" + "50" + "8b00" + "ff5008") // surface->Release: the device holds it
	emit("85db")                                //
	local(jne, "drop")                          //
	emit("83c440" + "5b5f5e")                   //
	to(jmp, swapRestore)                        //
	label("drop")                               //
	local(call, "letgo")                        //
	label("retry")                              // the shipped loop, without releasing everything twice
	emit("83c440" + "5b5f" + "33f6")            // esi stays pushed, as the loop pops it
	to(jmp, swapResetRetry)                     //
	label("shipped")                            //
	emit("83c440" + "5b5f5e")                   //
	addr("a1", deviceLostFn)                    //
	to(jmp, swapResetResume)                    //

	// 2) the end of the game's release: its last callback, then our chain
	label("release")
	addr("a1", deviceReleaseFn)
	emit("85c0" + "7402" + "ffd0")
	label("letgo")
	emit("565351")                       // push esi; push ebx; push ecx (a slot)
	addr("8b1d", backBufferPtr)          //
	emit("837b1800")                     // no chain?
	local(je, "done")                    //
	addr("8b35", d3dDevice)              //
	emit("8bc4" + "50" + "6a006a006a00") //
	emit("56" + "8b06" + "ff5048")       // GetBackBuffer(0, 0, MONO): the device's own
	emit("85c0")                         //
	local(jne, "depth")                  //
	emit("ff3424" + "6a00")              //
	emit("56" + "8b06" + "ff9094000000") // SetRenderTarget(0, it)
	emit("8b0424" + "50" + "8b00" + "ff5008")
	label("depth")
	emit("6a00" + "56" + "8b06" + "ff909c000000") // SetDepthStencilSurface(NULL)
	emit("8b4318" + "83631800")                   // the chain; the raster forgets it
	emit("50" + "8b00" + "ff5008")                // Release
	label("done")
	emit("595b5e" + "c3")

	// 3) Present after a clear to black: eax = the device
	label("present")
	addr("8b0d", backBufferPtr)
	emit("8b4918" + "85c9")
	local(je, "devicePresent")
	emit("6a006a006a006a006a00" + "51" + "8b09" + "ff510c") // chain->Present(0, 0, 0, 0, 0)
	to(jmp, swapPresentDone)
	label("devicePresent")
	emit("8b08" + "8b5144")
	to(jmp, swapPresentBack)

	// 4) the screenshot's GetBackBuffer: eax = the device
	label("capture")
	emit("8d542418")
	addr("8b0d", backBufferPtr)
	emit("8b4918" + "85c9")
	local(je, "deviceCapture")
	emit("52" + "6a006a00" + "51" + "8b09" + "ff5114") // chain->GetBackBuffer(0, MONO, edx)
	to(jmp, swapCaptureDone)
	label("deviceCapture")
	emit("8b08" + "52")
	to(jmp, swapCaptureBack)

	for _, r := range refs {
		at, ok := labels[r.name]
		if !ok {
			panic("resizeswap: no label " + r.name)
		}
		copy(c[r.at:], le32(uint32(at-(r.at+4))))
	}
	if uint32(len(c)) > room {
		panic("resizeswap: cave exceeds .dgx room")
	}
	off := func(n string) uint32 { return uint32(labels[n]) }
	return swapCaves{c, off("reset"), off("release"), off("present"), off("capture")}
}

func resizeSwapSites() []dragGrabSite {
	va, _, _ := dgxPieceAt("resizeswap")
	s := resizeSwapCode()
	jmp := func(site, off uint32) []byte { return append([]byte{0xE9}, le32(va+off-(site+5))...) }
	return []dragGrabSite{
		{swapResetSite, mustHex("a19000bd01"), jmp(swapResetSite, s.reset)},
		{swapReleaseSite, mustHex("a19800bd01"), jmp(swapReleaseSite, s.release)},
		{swapPresentSite, mustHex("8b088b5144"), jmp(swapPresentSite, s.present)},
		{swapCaptureSite, mustHex("8d54241852"), jmp(swapCaptureSite, s.capture)},
	}
}
