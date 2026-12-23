package sticky

import "core:os"

// odin run tools/sticky -- build/sticky-h1.wav float linger duet h1
// Revoice just the inner pair of bars in A'. Keep the rhythm of the
// original bass, lead and replies. The outer bars stay on G7.
harmony_study :: proc(name: string, i,a: int) {
	// H4 brightens the second IV bar. H5 reverses the two colors.
	if name == "h4" || name == "h5" {
		lydian := (name == "h4" && i == 1) || (name == "h5" && i == 0)
		harmony_study(lydian ? "h3" : "h1",i,a)
		return
	}
	if name != "h1" && name != "h2" && name != "h3" do os.exit(2)
	g := name == "h2"
	bright := name != "h1"
	bass: [2][8]int = {{-7,5,3,0,-3,-5,-4,-3},{-7,5,3,0,-7,-3,-2,-1}}
	chord := [4]int{15,19,21,24} // Bb D E G over C
	if name == "h3" {
		chord = {16,19,21,23} // B D E F# over C
		bass[0][2], bass[1][2] = 4,4
	}
	if g {
		chord = {16,18,23,26} // B C# F# A over G
		bass = {{0,12,11,7,6,-3,-1,2},{0,12,11,7,0,2,4,7}}
	}
	time := [2][8]int{{0,3,6,8,11,13,14,15},{0,3,5,7,9,12,13,15}}
	length := [2][8]f64{{2,.7,1.4,2.4,.8,.8,.8,.8},{2.5,.7,1.6,.75,2,.8,1.5,.8}}
	for p,j in bass[i] do hit(.Bass,a+time[i][j],p,length[i][j],.36)
	for p in chord {
		hit(.Clav,a+2,p,.64,.05)
		hit(.Clav,a+7,p,1.06,.047)
	}
	if i == 0 {
		keys(a+11,g ? 18 : 24,1.45,.115,true)
		keys(a+13,bright ? 23 : 22,1.3,.098,true)
	} else {
		for j in 4 ..= 5 do hit(.Clav,a+j,bright ? 23 : 22,.63,j==4 ? .136 : .101)
	}
	if len(os.args) > 6 && os.args[5] == "h4" {
		phrase_h4(os.args[6],i,a)
		return
	}
	for n in second_take[i+1] {
		p := n.pitch
		if bright && p == 34 do p = 35 // F to F#
		if g && p == 29 do p = 30 // C to C#
		if name == "h3" && p == 29 do p = 28 // B over C
		if name == "h1" && p == 29 do p = 27 // Bb over C
		hit(.Pipe,a+n.at,p,n.length,.19)
	}
}
