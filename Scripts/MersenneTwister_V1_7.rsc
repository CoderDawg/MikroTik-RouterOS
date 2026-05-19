# MikroTik Mersenne Twister pseudo-random number generator
# Version: 1.7
# Platform: RouterOS v7.22.1
#
# Release Notes
# v1.7
# - Formalized header and changelog presentation
# - Standardized internal naming and step-by-step comments
# - Simplified seeding and twist state updates
# - Clarified stats and output formatting
# - Fixed inclusive histogram bucket sizing so maxRand is counted
#
# Changelog
# v1.7: Documentation and readability refresh; fixed inclusive histogram bucket sizing so maxRand is counted
# v1.6: Baseline RouterOS implementation
#
# Configuration parameters
# numRands - Number of pseudorandom values to generate
:local numRands 100
# minRand - Lowest numeric range for generated values (must be non-negative)
:local minRand 0
# maxRand - Highest numeric range for generated values (must be non-negative)
:local maxRand 100
# showStats - Display distribution for generated numbers
:local showStats false
# onePerLine - Display generated values one per line when the program completes
:local onePerLine false
# autoSeed - Use a system-generated seed for value generation
:local autoSeed true
# seed - Static seed value used when autoSeed is false
:local seed 19650218
# wifiSeed - Use wireless statistics as part of seed generation
:local wifiSeed false

# Internal constants and state
:local mtSeedValues { 0x123; 0x234; 0x345; 0x456 }
:local mtSeedValuesLen [ :len $mtSeedValues ]
:local mtTwistOffset 397
:local mtUpperMask 0x80000000
:local mtLowerMask 0x7fffffff
:local mtTwistConstant 0x9908b0df
:local mtMagTable [ :toarray ( 0, $mtTwistConstant ) ]
:local rawValue 0
:local boundedValue 0
:local generatedValues
:local zeroCount 0
:local bucketCount 0
:local valueCounts [ :toarray $zeroCount ]

:global getMaxValue do={
    # Return the larger of two numeric values.
    :local value1 [ :tonum $1 ]
    :local value2 [ :tonum $2 ]
    :if ( $value1 > $value2 ) do={
        :return $value1
    }
    :return $value2
}

:global setArrayEntry do={
    # Replace a single array entry without rebuilding the full array.
    :local arrayValue $1
    :local arrayIndex [ :tonum $2 ]
    :local newValue [ :tonum $3 ]
    :return [ :toarray ( [ :pick $arrayValue 0 $arrayIndex ], $newValue, [ :pick $arrayValue ( $arrayIndex + 1 ) [ :len $arrayValue ] ] ) ]
}

:global temperMtValue do={
    # Apply the MT tempering transform to improve distribution quality.
    :local value [ :tonum $1 ]
    # Tempering step 1: mix high bits back into the value.
    :set value ( $value ^ ( $value >> 11 ) )
    :set value ( $value & 0xffffffff )
    # Tempering step 2: spread lower bits across a masked left shift.
    :set value ( $value ^ ( ( [ :tonum $value ] << 7 ) & 0x9d2c5680 ) )
    :set value ( $value & 0xffffffff )
    # Tempering step 3: apply the second left-shift mask.
    :set value ( $value ^ ( ( [ :tonum $value ] << 15 ) & 0xefc60000 ) )
    :set value ( $value & 0xffffffff )
    # Tempering step 4: final right shift mix.
    :set value ( $value ^ ( [ :tonum $value ] >> 18 ) )
    :set value ( $value & 0xffffffff )
    :return $value
}

:global getWirelessSeedSample do={
    # Collect wireless traffic statistics to diversify the seed.
    :put "Using wireless data for seed generation."

    # wifiIf - Name of wireless interface to sample
    :local wifiIfName "wlan1"
    # wifiFile - Temporary file used to gather wireless statistics
    :local wifiFileName "RndOutTraff"
    :local wifiSeedHigh 0
    :local wifiSeedLow 0
    :local attempt 1
    :local continue true

    :do {
        :put ("Attempt " . $attempt . " to gather wireless traffic statistics.")
        /interface monitor-traffic $wifiIfName once file=$wifiFileName
        /delay 3s

        :local wifiTextFile ($wifiFileName . ".txt")
        :local wifiTextContent [/file get [/file find name=$wifiTextFile] contents]

        :if ( [ :len $wifiTextContent ] < 1 ) do={
            :put "No content generated for wireless statistics."
        } else={
            :local trafficStart ( [ :tonum [ :find $wifiTextContent "tx-bits-per-second:" 0 ] ] + 20 )
            :local trafficEnd ( [ :tonum [ :find $wifiTextContent "bps" $trafficStart ] ] - 1 )
            :local trafficText [ :pick $wifiTextContent $trafficStart $trafficEnd ]
            :local trafficDecimalIndex [ :tonum [ :find $trafficText "." 0 ] ]

            :set wifiSeedHigh [ :tonum [ :pick $trafficText 0 $trafficDecimalIndex ] ]
            :set wifiSeedLow [ :tonum [ :pick $trafficText ( $trafficDecimalIndex + 1 ) ( $trafficDecimalIndex + 2 ) ] ]

            :if ( ( [ :len [ :tostr $wifiSeedHigh ] ] > 0 ) && ( [ :len [ :tostr $wifiSeedLow ] ] > 0 ) ) do={
                :set continue false
            } else={
                :if ( $attempt > 3 ) do={
                    :set wifiSeedHigh 0
                    :set wifiSeedLow 0
                    :set continue false
                }
            }

            /file remove [ /file find name=$wifiTextFile ]
        }

        :set attempt ( $attempt + 1 )
    } while=( $continue = true )

    :return [ :toarray ( $wifiSeedHigh, $wifiSeedLow ) ]
}

:global getSystemSeedValue do={
    # Create a seed dynamically from system events and optional wireless data.
    :local wifiSeedHigh 0
    :local wifiSeedLow 0

    :if ( $wifiSeed = true ) do={
        :local wifiSeedValues [ $getWirelessSeedSample ]
        :set wifiSeedHigh [ :pick $wifiSeedValues 0 ]
        :set wifiSeedLow [ :pick $wifiSeedValues 1 ]
    }

    :local secondMod ( [ :tonum [ :pick [ /system clock get time ] 6 8 ] ] % 6 )
    /delay 1s

    :local cpuLoadPercent [ /system resource get cpu-load ]
    :local timeText [ :tostr [ /system clock get time ] ]
    :local secondsOfDay ( [ :tonum [ :pick $timeText 0 2 ] ] * 3600 )
    :set secondsOfDay ( $secondsOfDay + ( [ :tonum [ :pick $timeText 3 5 ] ] * 60 ) )
    :set secondsOfDay ( $secondsOfDay + ( [ :tonum [ :pick $timeText 6 8 ] ] * ( [ :tonum $wifiSeedHigh ] + [ :tonum $wifiSeedLow ] ) ) )

    :local months [ :toarray "jan,feb,mar,apr,may,jun,jul,aug,sep,oct,nov,dec" ]
    :local dateText [ :tostr [ /system clock get date ] ]
    :local dayCount ( ( [ :tonum [ :find $months [ :pick $dateText 0 3 ] ] ] * 30 ) + [ :tonum [ :pick $dateText 4 6 ] ] )
    :local yearOffset ( ( [ :tonum [ :pick $dateText 7 [ :len $dateText ] ] ] - 2011 ) * 365 )
    :local systemUptime [ /system resource get uptime ]

    :return ( ( ( ( ( ( $yearOffset + $dayCount ) * 86400 ) + $secondsOfDay ) + [ :tonum $secondMod ] + [ :tonum $cpuLoadPercent ] + [ :tonum $systemUptime ] + [ :tonum $wifiSeedHigh ] + [ :tonum $wifiSeedLow ] ) * 1103515245 + 12345 ) & 0xffffffff )
}

# Main program entry point.
:put "Running..."

:if ( $maxRand < $minRand ) do={
    :error "maxRand must be greater than or equal to minRand."
}

:if ( $numRands < 0 ) do={
    :error "numRands must be zero or greater."
}

:local rangeSize ( $maxRand - $minRand + 1 )
:local bucketInitIndex 0
:for bucketInitIndex from=1 to=( $rangeSize - 1 ) do={
    :set valueCounts ( $valueCounts, $zeroCount )
}

# Select the seed source.
:if ( $autoSeed = false ) do={
    :put ("Using static seed stored in the script variable: " . $seed)
    :put "Numbers will be repeatable and deterministic."
} else={
    :put "Generating seed value from system events."
    :set seed [ $getSystemSeedValue ]
    :put ("Using dynamically generated system seed value: " . $seed)
}

# Step 1: Expand the initial seed into the MT state vector.
# Applies the standard MT initialization recurrence.
:put "Step 1: Initializing the state vector."
:local progressPct 0
:local mtStateLength 624
:local stepRemaining ( $mtStateLength - 1 )
:local progressStep [ $getMaxValue 1 ( $stepRemaining / 20 ) ]
:local mtStateIndex ( $mtStateLength + 1 )
:local seedStateIndex 0
# $mtVals[0..mtStateLength-1] stores the MT state vector.
:local mtVals [ :toarray ( [ :tonum $seed ] & 0xffffffff ) ]

:for seedStateIndex from=1 to=( $mtStateLength - 1 ) do={
    :if ( ( $seedStateIndex % $progressStep ) = 0 ) do={
        :set progressPct ( $progressPct + 5 )
        :put ("Step 1: " . $progressPct . "% completed.")
    }

    :local seedStateValue [ :tonum [ :pick $mtVals ( $seedStateIndex - 1 ) ] ]
    :set seedStateValue ( $seedStateValue ^ ( $seedStateValue >> 30 ) )
    :set seedStateValue ( $seedStateValue * 1812433253 )
    :set seedStateValue ( $seedStateValue + $seedStateIndex )
    :set seedStateValue ( $seedStateValue & 0xffffffff )
    :set mtVals [ $setArrayEntry $mtVals $seedStateIndex $seedStateValue ]
    :set mtStateIndex [ :tonum $seedStateIndex ]
}

# Step 2: Mix in the fixed MT seed array constants.
# Incorporates the reference seed material used by MT seeding.
:put "Step 2: Mixing in the seed array."
:set mtStateIndex ( $mtStateIndex + 1 )
:set seedStateIndex 1
:local seedArrayIndex 0
:local stepRemainingCount [ $getMaxValue $mtStateLength $mtSeedValuesLen ]
:set progressPct 0
:set stepRemaining ( [ :tonum $stepRemainingCount ] - 1 )
:set progressStep [ $getMaxValue 1 ( $stepRemaining / 20 ) ]

:while ( $stepRemainingCount > 0 ) do={
    :if ( ( $stepRemainingCount % $progressStep ) = 0 ) do={
        :set progressPct ( $progressPct + 5 )
        :put ("Step 2: " . $progressPct . "% completed.")
    }

    :local previousStateIndex ( ( $seedStateIndex - 1 ) % $mtStateLength )
    :local currentStateIndex ( $seedStateIndex % $mtStateLength )
    :local seedStateValue [ :tonum [ :pick $mtVals $previousStateIndex ] ]
    :set seedStateValue ( $seedStateValue ^ ( $seedStateValue >> 30 ) )
    :set seedStateValue ( $seedStateValue * 1664525 )
    :set seedStateValue ( ( [ :tonum [ :pick $mtVals $currentStateIndex ] ] ) ^ $seedStateValue )
    :set seedStateValue ( $seedStateValue + [ :tonum [ :pick $mtSeedValues $seedArrayIndex ] ] )
    :set seedStateValue ( $seedStateValue + [ :tonum $seedArrayIndex ] )
    :set seedStateValue ( $seedStateValue & 0xffffffff )
    :set mtVals [ $setArrayEntry $mtVals $currentStateIndex $seedStateValue ]

    :set seedStateIndex ( $seedStateIndex + 1 )
    :if ( $seedStateIndex >= $mtStateLength ) do={
        :set seedStateIndex 1
    }
    :set seedArrayIndex ( $seedArrayIndex + 1 )

    :if ( $seedArrayIndex >= $mtSeedValuesLen ) do={
        :set seedArrayIndex 0
    }

    :set stepRemainingCount ( $stepRemainingCount - 1 )
}

# Step 3: Ensure the state vector has a non-zero MSB.
# MT requires the high bit to remain set so the state cannot collapse to zero.
:put "Step 3: Finalizing the seeded state vector."
:set stepRemainingCount ( $mtStateLength - 1 )
:set stepRemaining $stepRemainingCount
:set progressStep [ $getMaxValue 1 ( $stepRemaining / 20 ) ]
:set progressPct 0

:while ( $stepRemainingCount > 0 ) do={
    :if ( ( $stepRemainingCount % $progressStep ) = 0 ) do={
        :set progressPct ( $progressPct + 5 )
        :put ("Step 3: " . $progressPct . "% completed.")
    }

    :local previousStateIndex ( ( $seedStateIndex - 1 ) % $mtStateLength )
    :local currentStateIndex ( $seedStateIndex % $mtStateLength )
    :local seedStateValue [ :tonum [ :pick $mtVals $previousStateIndex ] ]
    :set seedStateValue ( $seedStateValue ^ ( $seedStateValue >> 30 ) )
    :set seedStateValue ( $seedStateValue * 1566083941 )
    :set seedStateValue ( ( [ :tonum [ :pick $mtVals $currentStateIndex ] ] ) ^ $seedStateValue )
    :set seedStateValue ( $seedStateValue - $seedStateIndex )
    :set seedStateValue ( $seedStateValue & 0xffffffff )
    :set mtVals [ $setArrayEntry $mtVals $currentStateIndex $seedStateValue ]

    :set seedStateIndex ( $seedStateIndex + 1 )
    :if ( $seedStateIndex >= $mtStateLength ) do={
        :set seedStateIndex 1
    }

    :set stepRemainingCount ( $stepRemainingCount - 1 )
}

# Force the MSB to remain set.
:set mtVals [ :toarray ( [ :tonum 0x80000000 ], [ :pick $mtVals 1 [ :len $mtVals ] ] ) ]
:put "Initialization completed."

# Step 4: Generate pseudorandom numbers from the MT state.
# Draws, tempers, and maps each value into the requested range.
:put "Starting number generation."
:local outputRangeSize ( $maxRand - $minRand + 1 )
:local generatedIndex 0

:for generatedIndex from=0 to=( $numRands - 1 ) do={
    :put ("Generating random number " . ( $generatedIndex + 1 ) . " of " . $numRands . ".")

    :if ( $mtStateIndex >= $mtStateLength ) do={
        :if ( $mtStateIndex = ( $mtStateLength + 1 ) ) do={
            :put "** ERROR: state vector array is uninitialized. **"
            :error "Unrecoverable error: program terminated."
        }

        # Refresh the state vector after the current batch has been exhausted.
        :local twistStateIndex 0
        :local twistProgressCount 0
        :local twistStateLength $mtStateLength
        :set stepRemaining $twistStateLength
        :set progressStep [ $getMaxValue 1 ( $stepRemaining / 20 ) ]
        :set progressPct 0

        # Twists each state element using the current value, the next value,
        # and the value mtTwistOffset positions ahead, with wrap-around.
        :while ( $twistStateIndex < $twistStateLength ) do={
            :if ( ( $twistProgressCount % $progressStep ) = 0 ) do={
                :put ("Twisting state vector: " . $progressPct . "% completed.")
                :set progressPct ( $progressPct + 5 )
            }

            :local currentStateValue [ :tonum [ :pick $mtVals $twistStateIndex ] ]
            :local nextStateIndex ( ( $twistStateIndex + 1 ) % $mtStateLength )
            :local nextStateValue [ :tonum [ :pick $mtVals $nextStateIndex ] ]
            :local offsetStateIndex ( ( $twistStateIndex + $mtTwistOffset ) % $mtStateLength )
            :local offsetStateValue [ :tonum [ :pick $mtVals $offsetStateIndex ] ]
            :local twistValue ( ( $currentStateValue & $mtUpperMask ) | ( $nextStateValue & $mtLowerMask ) )
            :local magTableValue [ :tonum [ :pick $mtMagTable ( [ :tonum $twistValue ] & 1 ) ] ]

            :set twistValue [ :tonum ( ( $offsetStateValue ^ ( $twistValue >> 1 ) ) ^ $magTableValue ) ]
            :set twistValue ( $twistValue & 0xffffffff )
            :set mtVals [ :toarray ( [ :pick $mtVals 0 $twistStateIndex ], $twistValue, [ :pick $mtVals ( $twistStateIndex + 1 ) [ :len $mtVals ] ] ) ]

            :set twistStateIndex ( $twistStateIndex + 1 )
            :set twistProgressCount ( $twistProgressCount + 1 )
        }

        :set mtStateIndex 0
    }

    :set rawValue [ :tonum [ :pick $mtVals $mtStateIndex ] ]
    :set mtStateIndex ( $mtStateIndex + 1 )

    # Step 5: Temper the raw MT value and map it into the requested range.
    # Tempering improves equidistribution before range reduction.
    :set rawValue [ $temperMtValue $rawValue ]
    :set boundedValue ( ( $rawValue & 0x7fffffff ) % $outputRangeSize + $minRand )
    :set bucketCount [ :tonum [ :pick $valueCounts ( $boundedValue - $minRand ) ] ]
    :set bucketCount ( $bucketCount + 1 )
    :set generatedValues [ :toarray ( $generatedValues, $boundedValue ) ]

    # Step 6: Track the frequency of each generated output value.
    # Builds the optional histogram used by the statistics view.
    :local bucketIndex ( $boundedValue - $minRand )
    :if ( $bucketIndex = 0 ) do={
        :set valueCounts [ :toarray ( [ :tonum $bucketCount ], [ :pick $valueCounts 1 [ :len $valueCounts ] ] ) ]
    } else={
        :set valueCounts [ :toarray ( [ :pick $valueCounts 0 $bucketIndex ], [ :tonum $bucketCount ], [ :pick $valueCounts ( $bucketIndex + 1 ) [ :len $valueCounts ] ] ) ]
    }

    :if ( [ :len [ :tostr $rawValue ] ] < 1 ) do={
        :put "** DIAGNOSTICS **"
        :put ("rawValue(" . $rawValue . ") mtStateIndex(" . $mtStateIndex . ") seed(" . $seed . ") len_mt(" . [ :len $mtVals ] . ")")
        :put "Contents of $mtVals array:"
        :put $mtVals
        :error "** ERROR ** Program execution halted; no random value generated."
    }
}

:if ( $showStats = true ) do={
    # Step 7: Render the optional distribution summary.
    # Reports the observed frequency of each output value.
    :if ( $autoSeed = true ) do={
        :put ("Used dynamically generated seed value: " . $seed)
    } else={
        :put ("Used static seed based on the script seed value: " . $seed)
    }

    :put "Distribution of numbers generated [ #/Occurrence ]"
    :local generatedTotal 0
    :local statsBucketIndex 0

    :for statsBucketIndex from=0 to=( [ :len $valueCounts ] - 1 ) do={
        # Builds one histogram row with fixed-width labels and capped bars.
        :local seenCount [ :tonum [ :pick $valueCounts $statsBucketIndex ] ]
        :set generatedTotal ( $generatedTotal + $seenCount )
        :set boundedValue ( $statsBucketIndex + $minRand )

        :local histogramLine ( $boundedValue . "/" . $seenCount )
        :local paddingIndex 0
        :local paddingCount ( 16 - [ :len [ :tostr $histogramLine ] ] )
        :if ( $paddingCount > 0 ) do={
            :for paddingIndex from=1 to=( $paddingCount ) do={
                :set histogramLine ( " " . $histogramLine )
            }
        }

        :set histogramLine ( "[" . $histogramLine . "] " )
        :local barCount [ :tonum $seenCount ]
        :if ( $barCount > 62 ) do={
            :set barCount 62
        }

        :local barFillIndex 1
        :while ( $barFillIndex <= $barCount ) do={
            :set histogramLine [ :tostr ( $histogramLine . "*" ) ]
            :set barFillIndex ( $barFillIndex + 1 )
        }

        :put $histogramLine
    }

    :put ("Generated value total: " . $generatedTotal)
}

:if ( $onePerLine = true ) do={
    # Step 8: Emit the generated values in the requested format.
    # One value per line supports downstream processing.
    :foreach generatedValue in=( $generatedValues ) do={
        :put $generatedValue
    }
} else={
    # Preserves the default compact array output for interactive inspection.
    :put $generatedValues
}

:put "Done."
