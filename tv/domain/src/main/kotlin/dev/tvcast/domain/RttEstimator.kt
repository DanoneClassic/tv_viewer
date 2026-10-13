package dev.tvcast.domain

import kotlin.math.floor

/**
 * The smoothed round-trip time of the control connection (docs/protocol.md §4.10): an EWMA of the
 * samples with alpha = 1/8, as in TCP's SRTT. An immutable value: [withSample] returns the next one.
 * The fraction is kept between samples, so a run of small differences still moves the estimate.
 */
data class RttEstimator private constructor(private val smoothed: Double?) {
    constructor() : this(null)

    /** The estimate in whole ms (half rounds up), or null before the first sample. */
    val smoothedMs: Long? get() = smoothed?.let { floor(it + HALF).toLong() }

    /** This estimate after a round trip of [sampleMs]; a negative one (the clock ran backwards) is ignored. */
    fun withSample(sampleMs: Long): RttEstimator = when {
        sampleMs < 0 -> this
        smoothed == null -> RttEstimator(sampleMs.toDouble())
        else -> RttEstimator(smoothed + (sampleMs - smoothed) * ALPHA)
    }

    private companion object {
        const val ALPHA = 1.0 / 8
        const val HALF = 0.5
    }
}
