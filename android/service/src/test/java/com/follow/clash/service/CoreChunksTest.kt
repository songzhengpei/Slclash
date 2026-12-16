package com.follow.clash.service

import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class CoreChunksTest {
    private val chunks = listOf(byteArrayOf(1), byteArrayOf(2), byteArrayOf(3))

    @Test
    fun eachFragmentRequiresItsOwnAcknowledgement() = runBlocking {
        val seen = mutableListOf<Boolean>()
        var late: (() -> Unit)? = null
        val sent = withTimeout(5_000) {
            sendAcknowledgedChunks(chunks, ackMs = 100) { chunk, last, ack ->
                seen += last
                if (chunk[0] == 1.toByte()) {
                    ack()
                    ack()
                    late = ack
                } else {
                    late?.invoke()
                }
            }
        }
        assertFalse(sent)
        late?.invoke()
        assertEquals(listOf(false, false), seen)
    }

    @Test
    fun transferDeadlineCanPreemptAnIndividualAck() = runBlocking {
        withTimeout(5_000) {
            val sent = sendAcknowledgedChunks(chunks, ackMs = 60_000, totalMs = 50) { _, _, _ -> }
            assertFalse(sent)
        }
    }

    @Test
    fun normalTransferHasOneFinalChunkAndEmptyPayloadIsUnconfirmed() = runBlocking {
        val final = mutableListOf<Boolean>()
        assertTrue(sendAcknowledgedChunks(chunks) { _, last, ack ->
            final += last
            ack()
        })
        assertEquals(listOf(false, false, true), final)
        assertFalse(sendAcknowledgedChunks(emptyList()) { _, _, _ -> error("empty") })
    }
}
