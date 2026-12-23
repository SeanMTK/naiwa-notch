using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;

partial class Room
{
    enum Visit { Seated, Leave, Rest, Walk, Idle, Stretch, Yawn, Peek, Window, Return, Water, Exercise, Bed }
    Visit visit, previousVisit, restAfter;
    bool Away => visit != Visit.Seated;
    bool CanAsk => visit is Visit.Seated or Visit.Rest or Visit.Walk or Visit.Idle or Visit.Stretch or Visit.Yawn or Visit.Peek or Visit.Window;
    const double Chair = 436.42;
    double frogX = Chair, departure, destination, elapsed, walkSeconds, hold, question = -1;
    int steps;
    readonly Stopwatch motionClock = new();
    readonly Dictionary<string, BitmapSource> sprites = new();
    Canvas? floor;
    Image? walker;
    Border? seatChoice;
    string? overlayKey;

    void SetSeat(bool away)
    {
        // Pending focus completions are independent of the three seat-only reminders.
        for (int n = pending.Count; n > 0; --n)
        {
            var item = pending.Dequeue();
            if (item != "water" && item != "move") pending.Enqueue(item);
        }
        water = away || asleep || prefs.Water == 0 ? DateTime.MaxValue : Now.AddMinutes(prefs.Water);
        move = away || asleep || prefs.Move == 0 ? DateTime.MaxValue : Now.AddMinutes(prefs.Move);
        activeSince = Now;
        idleShown = false;
    }

    void ResetSeat()
    {
        visit = previousVisit = Visit.Seated;
        question = -1;
        frogX = Chair;
        motionClock.Reset();
        SetSeat(false);
    }

    void SettleVisit()
    {
        if (CanAsk) return;
        switch (visit)
        {
            case Visit.Return:
                ResetSeat();
                break;
            case Visit.Bed:
                SleepNow(true);
                break;
            default:
                frogX = destination;
                VisitPlace(Visit.Rest);
                motionClock.Reset();
                break;
        }
    }

    void VisitPlace(Visit next)
    {
        if (next == Visit.Leave) SetSeat(true);
        if (next is Visit.Walk or Visit.Window or Visit.Idle or Visit.Stretch or Visit.Yawn or Visit.Peek) previousVisit = next;
        if (next == Visit.Rest) restAfter = visit;
        visit = next;
        question = -1;
        elapsed = 0;
        departure = frogX;
        destination = next switch
        {
            Visit.Window => 128.5,
            Visit.Bed => 111.3,
            Visit.Return => Chair,
            Visit.Exercise => 220.5,
            Visit.Water => 368.7,
            Visit.Walk => frogX > 339 || (frogX > 195 && Random.Shared.Next(2) == 0)
                ? 109 + Random.Shared.NextDouble() * (frogX - 188)
                : frogX + 79 + Random.Shared.NextDouble() * (Chair - frogX - 79),
            _ => frogX
        };
        steps = Math.Max(2, (int)Math.Round(Math.Abs(destination - departure) / 13.87) + 1);
        walkSeconds = Math.Abs(destination - departure) < 0.5 ? 0 :
            steps * (next == Visit.Walk ? 0.374 : next == Visit.Window ? 0.354 : 0.18);
        hold = 5 + Random.Shared.NextDouble() * 10;
        motionClock.Restart();
        RenderVisit();
    }

    void PickVisit()
    {
        Visit choice;
        do
        {
            var roll = Random.Shared.Next(100);
            choice = roll < 30 ? Visit.Walk : roll < 55 ? Visit.Window : roll < 75 ? Visit.Idle :
                roll < 85 ? Visit.Stretch : roll < 95 ? Visit.Yawn : Visit.Peek;
        } while (choice == previousVisit);
        VisitPlace(choice);
    }

    void AttachWalker(Grid room)
    {
        overlayKey = null;
        floor = new Canvas { IsHitTestVisible = false };
        room.Children.Add(floor);
        walker = new Image { Width = 84, Height = 101, Stretch = Stretch.Fill, RenderTransformOrigin = new Point(0.5, 0.5) };
        RenderOptions.SetBitmapScalingMode(walker, BitmapScalingMode.NearestNeighbor);
        Canvas.SetTop(walker, 79.5);
        floor.Children.Add(walker);
        seatChoice = new Border
        {
            Background = Brushes.Cornsilk,
            BorderBrush = Brushes.Black,
            BorderThickness = new Thickness(2),
            CornerRadius = new CornerRadius(8),
            Padding = new Thickness(8, 4, 8, 4),
            Cursor = Cursors.Hand,
            Child = new TextBlock { FontSize = 12, FontWeight = FontWeights.Bold, Foreground = Brushes.Black },
            HorizontalAlignment = HorizontalAlignment.Left,
            VerticalAlignment = VerticalAlignment.Top,
            Visibility = Visibility.Collapsed
        };
        var button = seatChoice;
        button.MouseEnter += (_, _) => button.Background = Brushes.Gold;
        button.MouseLeave += (_, _) => button.Background = Brushes.Cornsilk;
        button.MouseLeftButtonDown += (_, e) =>
        {
            e.Handled = true;
            if (question >= 0 && CanAsk && !busy && !confirm && alert == null)
                VisitPlace(Away ? Visit.Return : Visit.Leave);
        };
        room.Children.Add(button);
        if (Away && !busy) RenderVisit();
    }

    bool FrogAt(Point point) => Away ? Math.Abs(point.X - frogX) <= 25 && point.Y is >= 101 and <= 176 :
        Box("room.frog").Contains(point);

    bool ClickWalker(Point point)
    {
        if (asleep) return false;
        if (!CanAsk) return true;
        if (FrogAt(point))
        {
            question = 0;
            motionClock.Restart();
            RenderVisit();
            return true;
        }
        if (Away && Box("room.seat").Contains(point))
        {
            VisitPlace(Visit.Return);
            return true;
        }
        if (question >= 0)
        {
            question = -1;
            RenderVisit();
        }
        if (Away)
        {
            if (Box("room.bed").Contains(point))
            {
                manualNap = true;
                VisitPlace(Visit.Bed);
                return true;
            }
            if (Box("room.move").Contains(point) || Box("room.water").Contains(point))
            {
                VisitPlace(point.X < 288 ? Visit.Exercise : Visit.Water);
                return true;
            }
        }
        return false;
    }

    void RenderVisit()
    {
        if (walker == null || seatChoice == null || page != "home") return;
        timer.Interval = TimeSpan.FromMilliseconds(50);
        var asking = question >= 0;
        seatChoice.Visibility = question >= 0.22 ? Visibility.Visible : Visibility.Collapsed;
        if (asking)
        {
            ((TextBlock)seatChoice.Child).Text = Away ? T("回到座位", "Back to seat") : T("离开座位", "Leave seat");
            seatChoice.Margin = new Thickness(frogX > 280 ? frogX - 117 : frogX + 30, Away ? 68 : 57, 0, 0);
        }
        void Scene(string key)
        {
            walker.Visibility = key == "exit24" ? Visibility.Visible : Visibility.Hidden;
            if (key == overlayKey) return;
            overlayKey = key;
            overlay.Source = key == "" ? null : Load(Theme + key);
        }
        void Sprite(string key, bool right = false)
        {
            Scene("exit24");
            if (!sprites.TryGetValue(key, out var sprite)) sprites[key] = sprite = Load("roam" + key);
            walker.Source = sprite;
            walker.RenderTransform = right ? new ScaleTransform(-1, 1) : Transform.Identity;
            Canvas.SetLeft(walker, frogX - 42);
        }
        if (!Away) { Scene(asking && question > 0.09 ? "look" : ""); return; }
        if (asking || alert != null) { Sprite("rest0"); return; }
        double turn = walkSeconds == 0 ? 0 : visit is Visit.Walk or Visit.Window ? .54 : .28;
        double t = elapsed - turn - walkSeconds;
        bool right = destination > departure;
        if (t < 0)
        {
            if (elapsed < turn) { Sprite("turn" + (int)(12 * elapsed / turn), right); return; }
            double p = Math.Clamp((elapsed - turn) / walkSeconds * steps, 0, steps);
            double distance = p < 1 ? p * p / 2 : p > steps - 1 ? steps - 1 - (steps - p) * (steps - p) / 2 : p - 0.5;
            frogX = departure + (destination - departure) * distance / (steps - 1);
            int i = Math.Min(steps - 1, (int)p);
            int cycle = i == 0 ? 0 : i == steps - 1 ? 3 : 2 - i % 2;
            Sprite("step" + (cycle * 8 + Math.Min(7, (int)((p - i) * 8))), right);
            return;
        }
        frogX = destination;
        // The prop clips begin in left profile and the chair jump in right profile.
        if (visit is Visit.Water or Visit.Exercise or Visit.Window or Visit.Bed or Visit.Return)
        {
            bool faceRight = visit == Visit.Return;
            bool reverse = walkSeconds > 0 && right != faceRight;
            double settle = reverse ? 0.5 : walkSeconds == 0 ? 0.25 : 0;
            if (t < settle)
            {
                double turnProgress = (t - settle + 0.25) / 0.25;
                Sprite("turn" + Math.Min(12, (int)(Math.Abs(turnProgress) * 12)),
                    turnProgress < 0 ? right : faceRight);
                return;
            }
            t -= settle;
        }
        int frame = (int)(t * 20);
        switch (visit)
        {
            case Visit.Leave when frame < 63: Scene("leave" + frame); break;
            case Visit.Return when frame < 20: Scene("return" + frame); break;
            case Visit.Return: ResetSeat(); RenderVisit(); break;
            case Visit.Walk when frame < 13: Sprite("turn" + (12 - frame), right); break;
            case Visit.Window when frame < 63: Sprite("window" + frame); break;
            case Visit.Stretch when frame < 92: Sprite("stretch" + frame); break;
            case Visit.Yawn when frame < 104: Sprite("yawn" + frame); break;
            case Visit.Peek when frame < 112: Sprite("peek" + frame); break;
            case Visit.Idle when frame < 92: Sprite("idle" + frame); break;
            case Visit.Water when frame < 71: Scene("sip" + frame); break;
            case Visit.Exercise when frame < 164:
                Scene((prefs.English && File.Exists(Delta(Theme + "enlift" + frame)) ? "enlift" : "lift") + frame);
                break;
            case Visit.Bed when frame < 57: Scene("tuck" + frame); break;
            case Visit.Bed: SleepNow(true); break;
            case Visit.Rest when frame < 15 && restAfter == Visit.Window:
                Sprite("window" + (14 - frame)); break;
            case Visit.Rest when frame < 28 && restAfter == Visit.Window:
                Sprite("turn" + (27 - frame)); break;
            case Visit.Rest when frame < 13 && restAfter is Visit.Leave or Visit.Water or Visit.Exercise:
                Sprite("turn" + (12 - frame), restAfter == Visit.Exercise); break;
            case Visit.Rest when t < hold: Sprite("rest" + (frame % 64)); break;
            case Visit.Rest: PickVisit(); break;
            default: VisitPlace(Visit.Rest); break;
        }
    }

    void TickVisit()
    {
        if (page != "home" || alert != null || busy || confirm || asleep || (!Away && question < 0)) return;
        var delta = Math.Min(0.25, motionClock.Elapsed.TotalSeconds);
        motionClock.Restart();
        if (question >= 0)
        {
            question += delta;
            if (question >= 3.18) question = -1;
        }
        else elapsed += delta;
        RenderVisit();
        if (!CanAsk) leave = Now.AddMilliseconds(250);
    }
}
