# A pseudo random number generator MikroTik script. 
# Based on the Mersenne Twister pseudorandom number algorithm. 
# v1.5 Tested and Developed on ROS v5.8

# Configuration Parameters
# numRands - Number of pseudorandom number values to generate
:local numRands 100
# minRand - Lowest numeric range for generated values (must be positive value)
:local minRand 0 
# maxRand - Highest numeric range for generated values (must be positive value)
:local maxRand 100
# showStats - Displays distribution for generated numbers (default false)
:local showStats false
# onePerLine - Display generated values one per line on program completions (default false)
:local onePerLine false
# autoSeed - Use a system generated seed for value generation (default true)
:local autoSeed true
# seed - Static seed value above Boolean value must be false to use (default 19650218)
:local seed 19650218
# Remaining values are associated with system generated seed values, blnGeneratedSeed=true to use
# wifiSeed - Use wireless statistics as part of seed generation, experimental (default false)
:local wifiSeed false
# wifiIf - Name of wireless interface, above wifiSeed must be true (default wlan1)
:local wifiIf "wlan1"
# wifiFile - Temporary file used to gather wireless statistics
:local wifiFile "RndOutTraff"
# No need to modify variable beyond this line
:local seedVals { 0x123; 0x234; 0x345; 0x456 }
:local seedValsLen [ :len $seedVals ]
:local rawNums
:local outVals
:local mtLen 624
:local mtOff 397
:local upMask 0x80000000
:local loMask 0x7fffffff
:local matA 0x9908b0df
:local mag01 [ :toarray ( 0, $matA ) ]
:local prog 0
:local pct 0
:local mtVals
:local mtIdx  ( $mtLen + 1 )
:local total 0
:local wifiHi 0
:local wifiLo 0
:local rndNum 0
:local count 0
:local counts [ :toarray $count ]
:put "Running..."
:for idx from=( $minRand ) to=( $maxRand - 1 ) do={
    :set counts ( $counts, $count )
} 
:if ( $autoSeed = true ) do={
    :put "Generating seed value from system events."
    :local uptime [ /system resource get uptime ];
    :if ( $wifiSeed = true ) do={
        :put "Using wireless for seed generation."
        :local attIdx 1
        :local cont true
        :do {
            :put "Attempt $attIdx to gather wireless traffic statistics."
            /interface monitor-traffic $wifiIf once file=$wifiFile
            /delay 3s
            :local wifiTxt ($wifiFile . ".txt")
            :local wifiContent [/file get [/file find name=$wifiTxt] contents]
            :if ( [ :len $wifiContent ] < 1 ) do={
                :put "No content generated for wireless statistics."
            } else={
                :local txIdx ( [ :tonum [ :find $wifiContent \
                  "tx-bits-per-second:" 0 ] ] + 20 )
                :local txTxt [ :pick $wifiContent $txIdx ( [ :tonum \
                  [ :find $wifiContent "bps" $txIdx ] ] - 1 ) ]
                :local txDecIdx [ :tonum [ :find $txTxt "." 0 ] ]
                :set wifiHi [ :tonum [ :pick $txTxt 0 $txDecIdx ] ]
                :set wifiLo [ :tonum [ :pick $txTxt ( $txDecIdx + 1 ) \
                  ( $txDecIdx + 2 ) ] ] 
                :if ( [ :len [ :tostr $wifiHi ] ] > 0 ) do={
                    :if ( [ :len [ :tostr $wifiLo ] ] > 0 ) do={
                        :set cont false
                    }
                } else={
                    :if ( $attIdx > 3 ) do={
                        :set wifiHi 0
                        :set wifiLo 0
                        :set cont false
                    }
                }
                /file remove [ /file find name=$wifiTxt ];
            } 
            :set attIdx ( $attIdx + 1 )
        } while=( $cont = true )
    }
    :local secMod ( [ :tonum [ :pick [ /system clock get time ] 6 8 ] ] % 6 )
    /delay 1s
    :local cpuLoad [/system resource get cpu-load ];
    :local timeTxt [ :tostr [ /system clock get time ] ]
    :local daySecs ( ( [ :tonum [ :pick $timeTxt 0 2 ] ] ) * 3600 )
    :set daySecs ( $daySecs + ( ( [ :tonum [ :pick $timeTxt 3 5 ] ] ) * 60 ) )
    :set daySecs ( $daySecs + ( ( [ :tonum [ :pick $timeTxt 6 8 ] ] ) * ( \
      [ :tonum $wifiHi ] + [ :tonum $wifiLo ] ) ) )
    :local months [ :toarray "jan,feb,mar,apr,may,jun,jul,aug,sep,oct,nov,dec" ]
    :local dateTxt [ :tostr [ /system clock get date ] ]
    :local dayCnt ( ( [ :tonum [ :find $months \
      [ :pick $dateTxt 0 3 ] ] ] * 30 ) + [ :tonum [ :pick $dateTxt 4 6 ] ] )
    :local yrOff ( ( [ :tonum [ :pick $dateTxt 7 [ :len $dateTxt ] ] ] - 2011 ) * 365 )
    :set seed ( ( ( ( $yrOff  + $dayCnt ) * 86400 ) + $daySecs ) + \
      [ :tonum $secMod ] + [ :tonum $cpuLoad ] + \
      [ :tonum $uptime ] + [ :tonum $wifiHi ] + [ :tonum $wifiLo ] )
	:set seed ( ( $seed * 1103515245 + 12345 ) & 0xffffffff )
    :put "Using system dynamically generated seed value: $seed"
 } else {
    :put "Using static seed stored in script variable with value: $seed"
    :put "Numbers will be testable and repeatable (deterministic)."
 }
# End of creating seed
# $mtVals[mtLen] is array for the state vector
:put "Step 1: Initializing (seeding) array for state vector."
:set mtVals [ :toarray ( [ :tonum $seed ] & 0xffffffff ) ]
:set total ( $mtLen - 1 )
:set prog ( $total / 20 )
:set pct 0
# if ( $mtIdx  = mtLen+1 ) means mtVals[mtLen] is not initialized */
:set mtIdx  ( $mtLen + 1 )
:for attIdx from=1 to=( $mtLen - 1 ) do={
    :if ( ( $attIdx % $prog ) = 0 ) do={
        :set pct ( $pct + 5 )
        :put "Step 1: $pct% completed."
    }
    :local newVal [ :tonum [ :pick $mtVals ( $attIdx - 1 ) ] ]
    :set newVal ( $newVal ^ ( $newVal >> 30 ) )
    :set newVal ( $newVal * 1812433253 )
    :set newVal ( $newVal + $attIdx )
    :set newVal ( $newVal & 0xffffffff )
    :set mtVals [ :toarray ( [ :pick $mtVals 0 $attIdx ], $newVal ) ]
    :set mtIdx  [ :tonum $attIdx ]
}
:set mtIdx  ( $mtIdx  + 1 )
:put "Step 2: Starting initialization by array"
:local idx 1
:local jIdx 0
:local left [ :tonum $seedValsLen ]
:if ( $mtLen > $seedValsLen ) do={
    :set left [ :tonum $mtLen ]
}
:local total ( [ :tonum $left ] - 1 )
:set prog ( $total / 20 )
:set pct 0
:while ( $left > 0 ) do={
    :if ( ( $left % $prog ) = 0 ) do={
        :set pct ( $pct + 5 )
        :put "Step 2: $pct% completed."
    }      
    :local newVal [ :tonum [ :pick $mtVals ( $idx - 1 ) ] ]
    :set newVal ( $newVal ^ ( $newVal >> 30 ) )
    :set newVal ( $newVal * 1664525 )
    :set newVal ( ( [ :tonum [ :pick $mtVals $idx ] ] ) ^ $newVal )
    :set newVal ( $newVal + ( [ :tonum [ :pick $seedVals $jIdx ] ] ) )
    :set newVal ( $newVal + [ :tonum $jIdx ] )
    :set newVal ( $newVal & 0xffffffff )
    :set mtVals [ :toarray ( [ :pick $mtVals 0 $idx ], $newVal, \
      [ :pick $mtVals ( $idx + 1 ) [ :len $mtVals ] ] ) ]
    :set idx ( $idx + 1 )
    :set jIdx ( $jIdx + 1 )
    :if ( $idx >= $mtLen ) do={
        :set mtVals [ :toarray ( [ :pick $mtVals ( $mtLen - 1 ) ], \
          [ :pick $mtVals 1 [ :len $mtVals ] ] ) ]
        :set idx 1
    }
    :if ( $jIdx >= $seedValsLen ) do={
        :set jIdx 0
    }
    :set left ( $left - 1 )
}
:put "Step 3: Last portion of initialization by array."
:set left ( $mtLen - 1 )
:set total $left 
:set prog ( $total / 20 )
:set pct 0
:while ( $left > 0 ) do={
    :if ( ( $left % $prog ) = 0 ) do={
        :set pct ( $pct + 5 )
        :put "Step 3: $pct% completed."
    }
    :local newVal [ :tonum [ :pick $mtVals ( $idx - 1 ) ] ]
    :set newVal ( $newVal ^ ( $newVal >> 30 ) )
    :set newVal ( $newVal * 1566083941 )
    :set newVal ( ( [ :tonum [ :pick $mtVals $idx ] ] ) ^ $newVal )
    :set newVal ( $newVal - $idx )
    :set newVal ( $newVal & 0xffffffff )
    :set mtVals [ :toarray ( [ :pick $mtVals 0 $idx ], $newVal, \
      [ :pick $mtVals ( $idx + 1 ) [ :len $mtVals ] ] ) ]
    :set idx ( $idx + 1 )
    :if ( $idx >= $mtLen ) do={
        :set mtVals [ :toarray ( [ :pick $mtVals ( $mtLen - 1 ) ], \
          [ :pick $mtVals 1 [ :len $mtVals ] ] ) ]
        :set  idx 1
    }
    :set left ( $left - 1 )
}
# MSB is 1; assuring non-zero initial array
:set mtVals [ :toarray ( [ :tonum 0x80000000 ], [ :pick $mtVals 1 \
  [ :len $mtVals]  ] ) ]
:put "Initialization completed."
# Main Program generate pseudorandom numbers
:put "Starting number generation."
:local rndVal 0
:for idx from=0 to=( $numRands - 1 ) do={
    :put ("Generating random number " . ( $idx + 1 ) . " of $numRands.")
    :if ( $mtIdx  >= $mtLen ) do={
        :if ( $mtIdx  = ( $mtLen + 1 ) ) do={
            :put "** ERROR state vector array is uninitalized. **"
            :error "Unrecoverable error program terminiated."
        }
        :local newVal 0
        :local nxtVal 0
        :local twIdx 0
        :set total ( $mtLen - $mtOff ) 
        :set prog ( $total / 20 )
        :set pct 0
        # Twist phase A: twIdx = 0 to mtLen-mtOff-1
        :while ( $twIdx < ( $mtLen - $mtOff ) ) do={
            :if ( ( $twIdx % $prog ) = 0 ) do={
                :put "Main Program phase A: $pct% completed."
                :set pct ( $pct + 5 )
            }
            :set newVal [ :tonum [ :pick $mtVals $twIdx ] ]
            :set nxtVal [ :tonum [ :pick $mtVals ( $twIdx + 1 ) ] ]
            :set rndVal [ :tonum ( ( $newVal & $upMask ) | \
              ( $nxtVal & $loMask ) ) ]
            :set newVal ( [ :tonum $rndVal ] & 1 )
            :set newVal [ :tonum [ :pick $mag01 $newVal ] ]
			:set nxtVal [ :tonum [ :pick $mtVals ( $twIdx + $mtOff ) ] ]
			:set newVal [ :tonum ( ( $nxtVal ^ ( $rndVal >> 1 ) ) ^ $newVal ) ]
			:set newVal ( $newVal & 0xffffffff )
            :if ( $twIdx < 1 ) do={
                :set mtVals ( $newVal, [ :pick $mtVals 1 [ :len $mtVals ] ] )
            } else={
                :set mtVals ( [ :pick $mtVals 0 $twIdx ], $newVal, \
                  [ :pick $mtVals ( $twIdx + 1 ) [ :len $mtVals ] ] ) 
            }
            :set twIdx ( $twIdx + 1 )
        }
        :set total ( $mtLen - 1 ) 
        :set prog ( $total / 20 )
        :set pct 0
        # Twist phase B: twIdx = mtLen-mtOff to mtLen-2
        :while ( $twIdx < ( $mtLen - 1 ) ) do={
            :if ( ( $twIdx % $prog ) = 0 ) do={
                :set pct ( $pct + 5 )
                :put "Main Program, Twist phase B: $pct% completed."
            }
            :set newVal [ :tonum [ :pick $mtVals $twIdx ] ]
            :set nxtVal [ :tonum [ :pick $mtVals ( $twIdx + 1 ) ] ]
            :set rndVal [ :tonum ( ( $newVal & $upMask ) | \
              ( $nxtVal & $loMask ) ) ]
	        :set newVal ( [ :tonum $rndVal ] & 1 )
            :set newVal [ :tonum [ :pick $mag01 $newVal ] ]
			:set nxtVal [ :tonum [ :pick $mtVals ( $twIdx + ( $mtOff - $mtLen ) ) ] ]
			:set newVal [ :tonum ( ( $nxtVal ^ ( $rndVal >> 1 ) ) ^ $newVal ) ]
			:set newVal ( $newVal & 0xffffffff )
			:if ( $twIdx < 1 ) do={
                :set mtVals ( $newVal, [ :pick $mtVals 1 [ :len $mtVals ] ] )
            } else={
                :set mtVals ( [ :pick $mtVals 0 $twIdx ], $newVal, \
                  [ :pick $mtVals ( $twIdx + 1 ) [ :len $mtVals ] ] ) 
            }
            :set twIdx ( $twIdx + 1 )
        }
        # Twist final element: twIdx = mtLen-1
        :set newVal [ :tonum [ :pick $mtVals ( $mtLen - 1 ) ] ]
        :set nxtVal [ :tonum [ :pick $mtVals 0 ] ]
        :set rndVal [ :tonum ( ( $newVal & $upMask ) | \
          ( $nxtVal & $loMask ) ) ]
        :set newVal ( [ :tonum $rndVal ] & 1 )
        :set newVal [ :tonum [ :pick $mag01 $newVal ] ]
		:set nxtVal [ :tonum [ :pick $mtVals ( $mtOff - 1 ) ] ]
		:set newVal [ :tonum ( ( $nxtVal ^ ( $rndVal >> 1 ) ) ^ $newVal ) ]
		:set newVal ( $newVal & 0xffffffff )
        :set mtVals ( [ :pick $mtVals 0 ( $mtLen - 1 ) ], $newVal, \
          [ :pick $mtVals [ :tonum $mtLen ] [ :len $mtVals ] ] ) 
        :set mtIdx  0
    }
    :set rndVal [ :tonum [ :pick $mtVals $mtIdx  ] ]
    :set mtIdx  ( $mtIdx  + 1 )
# Tempering (safer)
	:set rndVal [ :tonum ( $rndVal ^ ( $rndVal >> 11 ) ) ]
	:set rndVal ( $rndVal & 0xffffffff )

	:set rndVal [ :tonum ( $rndVal ^ ( ( [ :tonum $rndVal ] << 7 ) & 0x9d2c5680 ) ) ]
	:set rndVal ( $rndVal & 0xffffffff )

	:set rndVal [ :tonum ( $rndVal ^ ( ( [ :tonum $rndVal ] << 15 ) & 0xefc60000 ) ) ]
	:set rndVal ( $rndVal & 0xffffffff )

	:set rndVal [ :tonum ( $rndVal ^ ( [ :tonum $rndVal ] >> 18 ) ) ]
	:set rndVal ( $rndVal & 0xffffffff )
# End genrand_int32
    :set rawNums [ :toarray ( $rawNums, $rndVal ) ]
# Some Error checking
	:if ( [ :len [ :tostr $rndVal ] ] < 1 ) do={
        :put "** DIAGNOSTICS **"
        :put ("rndVal($rndVal) mtIdx ($mtIdx ) \
          seed($seed) len_mt(" . [ :len $mtVals ] . ")")
        :put "Contents of \$mtVals array:"
        :put $mtVals
        :error "** ERROR ** Program execution halted no \$rndVal value generated"
    }
# Done with error checking and diagnostic reporting    
	:local intRange ( $maxRand - $minRand + 1 )
	:set rndNum ( ( ( $rndVal & 0x7fffffff ) % $intRange ) + $minRand )
    :set outVals [ :toarray ( $outVals, $rndNum ) ]
    :set count [ :tonum [ :pick $counts ( $rndNum - $minRand ) ] ]
    :set count ( $count + 1 )
    :if ( ( $rndNum - $minRand ) = 0 ) do={
        :set counts [ :toarray ( [ :tonum $count ], [ :pick $counts 1 \
          [ :len $counts ] ] ) ]
    } else={
        :set counts [ :toarray ( [ :pick $counts 0 \
          ( $rndNum - $minRand ) ], [ :tonum $count ], \
          [ :pick $counts ( ( $rndNum - $minRand ) + 1 ) \
          [ :len $counts ] ] ) ]
    }
#    :put "Generated raw random number is $rndVal"
#    :put "Adjusted random value is: $rndNum"
}
:if ( $showStats = true ) do={
    :if ( $autoSeed = true ) do={
        :put "Used dyamically generated seed value: $seed"
    } else={
        :put "Used static seed based on script \$seed value: $seed"
    }
    :put "Distribution of Numbers Generated [ #/Occurence ]"
    :local totalGen 0
    :for idx from=0 to=( [ :len $counts ] - 1 ) do={
        :local intSeenCount [ :tonum [ :pick $counts $idx ] ]
        :set totalGen ( $totalGen + $intSeenCount )
        :set rndNum ( $idx + $minRand )
        :local lineTxt ( $rndNum . "/" . $intSeenCount )
        :for jIdx from=1 to=( 16 - [ :len [ :tostr $lineTxt ] ] ) do={
            :set lineTxt " $lineTxt"
        }
        :set lineTxt "[$lineTxt] "
        :local barCnt [ :tonum $intSeenCount ]
        :if ( $barCnt > 62 ) do={
            :set barCnt 62
        }
        :set jIdx 1
        :while ( $jIdx <= $barCnt ) do={
            :set lineTxt [ :tostr ( $lineTxt . "*" ) ]
            :set jIdx ( $jIdx + 1 )
        }
        :put "$lineTxt"
    }
    :put "Total random numbers generated: $totalGen"
}
:if ( $onePerLine = true ) do={
    :foreach intRndValue in=( $outVals ) do={
        :put $intRndValue
    }
} else={
#    :put $rawNums
    :put $outVals
}
:put "Done."




