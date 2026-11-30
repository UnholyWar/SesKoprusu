using System.Buffers.Binary;
using NAudio.Wave;

namespace SesKoprusu;

// Both streams use 8 kHz mono PCM16. Only the renderer writes this reference.
internal sealed class PlaybackEchoFilter
{
    const int HistorySize = 3200;
    readonly short[] history = new short[HistorySize];
    readonly short[] snapshot = new short[HistorySize];
    int next, available;

    public IWaveProvider TrackPlayback(IWaveProvider source) => new ReferenceProvider(source, this);

    void Record(ReadOnlySpan<byte> pcm)
    {
        lock (history)
        {
            for (int i = 0; i + 1 < pcm.Length; i += 2)
            {
                history[next] = BinaryPrimitives.ReadInt16LittleEndian(pcm[i..]);
                if (++next == HistorySize) next = 0;
            }
            available = Math.Min(HistorySize, available + pcm.Length / 2);
        }
    }

    public void RemoveEcho(Span<byte> pcm)
    {
        int samples = pcm.Length / 2;
        Span<short> microphone = stackalloc short[samples];
        double micEnergy = 0;
        for (int i = 0; i < samples; i++)
        {
            microphone[i] = BinaryPrimitives.ReadInt16LittleEndian(pcm[(i * 2)..]);
            if ((i & 3) == 0) micEnergy += (double)microphone[i] * microphone[i];
        }
        if (micEnergy == 0) return;

        int count;
        lock (history)
        {
            count = available;
            int start = (next - count + HistorySize) % HistorySize;
            int first = Math.Min(count, HistorySize - start);
            history.AsSpan(start, first).CopyTo(snapshot);
            history.AsSpan(0, count - first).CopyTo(snapshot.AsSpan(first));
        }

        int bestStart = -1;
        double bestScore = 0.49; // Require at least 0.7 absolute correlation.
        for (int start = count - samples; start >= 0; start--)
        {
            double dot = 0, energy = 0;
            for (int i = 0; i < samples; i += 4)
            {
                double reference = snapshot[start + i];
                dot += microphone[i] * reference;
                energy += reference * reference;
            }
            if (energy == 0) continue;
            double score = dot * dot / (micEnergy * energy);
            if (score <= bestScore) continue;
            bestScore = score;
            bestStart = start;
        }
        if (bestStart < 0) return;

        double fullDot = 0, fullEnergy = 0, fullMicEnergy = 0;
        for (int i = 0; i < samples; i++)
        {
            double reference = snapshot[bestStart + i];
            fullDot += microphone[i] * reference;
            fullEnergy += reference * reference;
            fullMicEnergy += (double)microphone[i] * microphone[i];
        }
        if (fullDot * fullDot < 0.49 * fullEnergy * fullMicEnergy) return;
        double gain = Math.Clamp(fullDot / fullEnergy, -2, 2);
        for (int i = 0; i < samples; i++)
        {
            var residual = (short)Math.Clamp(microphone[i] - gain * snapshot[bestStart + i], short.MinValue, short.MaxValue);
            BinaryPrimitives.WriteInt16LittleEndian(pcm[(i * 2)..], residual);
        }
    }

    sealed class ReferenceProvider(IWaveProvider source, PlaybackEchoFilter filter) : IWaveProvider
    {
        public WaveFormat WaveFormat => source.WaveFormat;

        public int Read(byte[] buffer, int offset, int count)
        {
            int read = source.Read(buffer, offset, count);
            filter.Record(buffer.AsSpan(offset, read));
            return read;
        }
    }
}
