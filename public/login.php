<?php
session_start();
require_once __DIR__ . "/../app/includes/csrf.php";

if (isset($_SESSION['user_id'])) {
    header("Location: dashboard.php");
    exit;
}

$V_error = $_GET['error'] ?? '';
?>
<!DOCTYPE html>
<html lang="en">

<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Login | Obilak</title>
    <link rel="preconnect" href="https://fonts.googleapis.com">
    <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
    <link href="https://fonts.googleapis.com/css2?family=Public+Sans:wght@400;500;600;700;800&display=swap"
        rel="stylesheet">
    <style>
        :root {
            color-scheme: dark;
            --red: #c82333;
            --dark: #2f3439;
            --ink: #212529;
            --photo: url("asset/login_bg.png");
        }

        *,
        *::before,
        *::after {
            box-sizing: border-box;
        }

        html,
        body {
            margin: 0;
        }

        body {
            font-family: "Public Sans", Arial, "Helvetica Neue", sans-serif;
            color: #fff;
            background: var(--dark);
        }

        /* Blurred photo background + dark tint */
        .stage {
            position: relative;
            min-height: 100vh;
            display: flex;
            align-items: center;
            justify-content: center;
            padding: 28px 20px;
            overflow: hidden;
        }

        .photo,
        .tint {
            position: absolute;
            inset: 0;
            pointer-events: none;
        }

        .photo {
            inset: -12px;
            background: var(--photo) center / cover no-repeat;
            filter: blur(2px);
        }

        .tint {
            background: linear-gradient(180deg, rgba(47, 52, 57, .45), rgba(47, 52, 57, .65));
        }

        /* Glass card */
        .login-card {
            position: relative;
            z-index: 2;
            width: 100%;
            max-width: 420px;
            padding: 34px 36px 26px;
            border: 0;
            border-radius: 8px;
            background: linear-gradient(135deg, rgba(255, 255, 255, .24), rgba(255, 255, 255, .08));
            -webkit-backdrop-filter: blur(22px) saturate(1.4);
            backdrop-filter: blur(22px) saturate(1.4);
            box-shadow: inset 0 1px 0 rgba(255, 255, 255, .35), 3px 3px 0 rgba(33, 37, 41, .9);
            text-shadow: 0 1px 2px rgba(0, 0, 0, .35);
        }

        @supports not ((backdrop-filter: blur(1px)) or (-webkit-backdrop-filter: blur(1px))) {
            .login-card {
                background: rgba(47, 52, 57, .88);
            }
        }

        .login-logo {
            display: block;
            width: 84px;
            height: auto;
            margin: 0 auto 16px;
            filter: drop-shadow(0 0 2px rgba(255, 255, 255, .7));
            cursor: pointer;
        }

        .login-title {
            margin: 0;
            text-align: center;
            font-size: 32px;
            font-weight: 800;
            letter-spacing: -.8px;
        }

        .login-subtitle {
            margin: 6px 0 22px;
            text-align: center;
            font-size: 14px;
            font-weight: 500;
            color: rgba(255, 255, 255, .82);
        }

        /* Error message */
        .alert-error {
            display: flex;
            align-items: center;
            gap: 10px;
            margin: 0 0 18px;
            padding: 11px 14px;
            border-radius: 6px;
            background: rgba(251, 227, 230, .95);
            color: #8f1a27;
            font-size: 14px;
            font-weight: 600;
            text-shadow: none;
            box-shadow: inset 4px 0 0 var(--red);
        }

        .alert-error svg {
            width: 18px;
            height: 18px;
            flex-shrink: 0;
            fill: var(--red);
        }

        /* Form fields */
        .field-label {
            display: block;
            margin: 0 0 6px;
            font-size: 13px;
            font-weight: 700;
        }

        .field-group {
            margin-bottom: 18px;
        }

        .input-wrapper {
            position: relative;
        }

        .form-input {
            width: 100%;
            height: 46px;
            border: 0;
            border-radius: 6px;
            background: rgba(255, 255, 255, .16);
            color: #fff;
            font: inherit;
            font-size: 15px;
            font-weight: 600;
            padding: 0 44px;
            text-shadow: none;
            box-shadow: inset 0 1px 0 rgba(255, 255, 255, .18);
        }

        .form-input::placeholder {
            color: rgba(255, 255, 255, .72);
            font-weight: 500;
        }

        .form-input:focus-visible {
            outline: 3px solid #fff;
            outline-offset: 2px;
            background: rgba(255, 255, 255, .24);
        }

        .input-icon {
            position: absolute;
            top: 50%;
            left: 14px;
            width: 18px;
            height: 18px;
            margin-top: -9px;
            display: flex;
            align-items: center;
            justify-content: center;
            color: rgba(255, 255, 255, .8);
            pointer-events: none;
        }

        .toggle-btn {
            position: absolute;
            top: 50%;
            right: 6px;
            width: 34px;
            height: 34px;
            margin-top: -17px;
            border: 0;
            border-radius: 6px;
            background: transparent;
            color: rgba(255, 255, 255, .85);
            cursor: pointer;
            padding: 0;
            display: flex;
            align-items: center;
            justify-content: center;
        }

        .toggle-btn:hover {
            background: rgba(255, 255, 255, .18);
        }

        .toggle-btn:focus-visible {
            outline: 3px solid #fff;
            outline-offset: 1px;
        }

        /* Submit button */
        .btn-login {
            width: 100%;
            height: 48px;
            margin-top: 8px;
            font: inherit;
            font-size: 16px;
            font-weight: 800;
            color: #fff;
            background: var(--red);
            border: 0;
            border-radius: 6px;
            cursor: pointer;
            text-shadow: none;
            box-shadow: 3px 3px 0 var(--ink);
            transition: transform .08s, box-shadow .08s;
        }

        .btn-login:hover {
            transform: translate(1px, 1px);
            box-shadow: 2px 2px 0 var(--ink);
        }

        .btn-login:active {
            transform: translate(3px, 3px);
            box-shadow: none;
        }

        .btn-login:focus-visible {
            outline: 3px solid #fff;
            outline-offset: 3px;
        }

        .login-footer {
            margin: 20px 0 0;
            text-align: center;
            font-size: 13px;
            color: rgba(255, 255, 255, .75);
        }

        @media (max-width: 440px) {
            .login-card {
                padding: 26px 22px 22px;
            }

            .login-title {
                font-size: 28px;
            }
        }
    </style>
</head>

<body>
    <div class="stage">
        <div class="photo"></div>
        <div class="tint"></div>

        <div class="login-card">

            <!-- Logo -->
            <img src="asset/login_logo_pin.png" alt="Obilak Logo" class="login-logo" id="loginLogoPin"
                style="cursor:pointer;">

            <!-- Title & subtitle -->
            <h1 class="login-title">Ugyon</h1>
            <p class="login-subtitle">BRGY to Municipal to Provincial</p>

            <!-- Error message -->
            <?php if ($V_error != '') { ?>
                <div class="alert-error">
                    <svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" fill="currentColor" viewBox="0 0 24 24">
                        <path
                            d="M12 2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm1 15h-2v-2h2v2zm0-4h-2V7h2v6z" />
                    </svg>
                    <?php
                    if ($V_error == 'empty') {
                        echo "Please enter username and password.";
                    } elseif ($V_error == 'inactive') {
                        echo "This account is inactive. Please contact the administrator.";
                    } else {
                        echo "Invalid username or password.";
                    }
                    ?>
                </div>
            <?php } ?>

            <!-- Login form -->
            <form action="../app/auth/login_process.php" method="post">
                <?php echo csrf_field(); ?>

                <!-- Username -->
                <div class="field-group">
                    <label class="field-label" for="username">Username</label>
                    <div class="input-wrapper">
                        <span class="input-icon">
                            <svg xmlns="http://www.w3.org/2000/svg" width="18" height="18" fill="currentColor"
                                viewBox="0 0 24 24">
                                <path
                                    d="M12 12c2.7 0 4.8-2.1 4.8-4.8S14.7 2.4 12 2.4 7.2 4.5 7.2 7.2 9.3 12 12 12zm0 2.4c-3.2 0-9.6 1.6-9.6 4.8v2.4h19.2v-2.4c0-3.2-6.4-4.8-9.6-4.8z" />
                            </svg>
                        </span>
                        <input type="text" id="username" name="username" class="form-input" placeholder="username"
                            required autofocus>
                    </div>
                </div>

                <!-- Password -->
                <div class="field-group">
                    <label class="field-label" for="loginPassword">Password</label>
                    <div class="input-wrapper">
                        <span class="input-icon">
                            <svg xmlns="http://www.w3.org/2000/svg" width="18" height="18" fill="currentColor"
                                viewBox="0 0 24 24">
                                <path
                                    d="M18 8h-1V6c0-2.8-2.2-5-5-5S7 3.2 7 6v2H6c-1.1 0-2 .9-2 2v10c0 1.1.9 2 2 2h12c1.1 0 2-.9 2-2V10c0-1.1-.9-2-2-2zm-6 9c-1.1 0-2-.9-2-2s.9-2 2-2 2 .9 2 2-.9 2-2 2zm3.1-9H8.9V6c0-1.7 1.4-3.1 3.1-3.1 1.7 0 3.1 1.4 3.1 3.1v2z" />
                            </svg>
                        </span>
                        <input type="password" id="loginPassword" name="password" class="form-input has-suffix"
                            placeholder="••••••••" required>
                        <button type="button" class="toggle-btn" id="togglePassword" aria-label="Show or hide password">
                            <!-- Eye icon (visible) -->
                            <svg id="iconEye" xmlns="http://www.w3.org/2000/svg" width="20" height="20"
                                fill="currentColor" viewBox="0 0 24 24">
                                <path
                                    d="M12 4.5C7 4.5 2.7 7.6 1 12c1.7 4.4 6 7.5 11 7.5s9.3-3.1 11-7.5C21.3 7.6 17 4.5 12 4.5zm0 12.5c-2.8 0-5-2.2-5-5s2.2-5 5-5 5 2.2 5 5-2.2 5-5 5zm0-8c-1.7 0-3 1.3-3 3s1.3 3 3 3 3-1.3 3-3-1.3-3-3-3z" />
                            </svg>
                            <!-- Eye-off icon (hidden) -->
                            <svg id="iconEyeOff" xmlns="http://www.w3.org/2000/svg" width="20" height="20"
                                fill="currentColor" viewBox="0 0 24 24" style="display:none;">
                                <path
                                    d="M12 7c2.8 0 5 2.2 5 5 0 .6-.1 1.2-.3 1.8l2.9 2.9c1.5-1.3 2.7-3 3.4-4.7C21.3 7.6 17 4.5 12 4.5c-1.4 0-2.7.3-3.9.7l2.1 2.1c.6-.2 1.1-.3 1.8-.3zM2.5 4.3l2 2 .4.4C3.3 8.1 2 9.9 1 12c1.7 4.4 6 7.5 11 7.5 1.6 0 3.1-.3 4.5-.9l.4.4 2.7 2.7 1.2-1.2L3.7 3.1 2.5 4.3zm5.2 5.2 1.4 1.4c-.1.4-.1.7-.1 1.1 0 1.7 1.3 3 3 3 .4 0 .7 0 1.1-.1l1.4 1.4c-.8.4-1.6.6-2.5.6-2.8 0-5-2.2-5-5 0-.9.2-1.7.7-2.4zm4.3-.8 2.8 2.8V11c0-1.7-1.3-3-3-3h-.2l.4.7z" />
                            </svg>
                        </button>
                    </div>
                </div>

                <button type="submit" class="btn-login" id="loginBtn">Login</button>
            </form>

            <p class="login-footer">Authorized personnel only</p>
        </div>
    </div>

    <script>
        const togglePassword = document.getElementById('togglePassword');
        const loginPassword = document.getElementById('loginPassword');
        const iconEye = document.getElementById('iconEye');
        const iconEyeOff = document.getElementById('iconEyeOff');

        togglePassword.addEventListener('click', () => {
            const isHidden = loginPassword.type === 'password';
            loginPassword.type = isHidden ? 'text' : 'password';
            iconEye.style.display = isHidden ? 'none' : '';
            iconEyeOff.style.display = isHidden ? '' : 'none';
        });
    </script>
    <script>
        // Hidden easter egg: click logo 4 times to go to Team page
        const loginLogoPin = document.getElementById('loginLogoPin');
        let logoClicks = 0;
        let logoTimer = null;

        function resetLogoClicks() {
            logoClicks = 0;
            if (logoTimer) {
                clearTimeout(logoTimer);
                logoTimer = null;
            }
        }

        // Reset on normal load and when coming back via back/forward cache
        window.addEventListener('pageshow', function () {
            resetLogoClicks();
        });

        if (loginLogoPin) {
            loginLogoPin.addEventListener('click', () => {
                logoClicks++;

                if (logoTimer) clearTimeout(logoTimer);
                logoTimer = setTimeout(resetLogoClicks, 800);

                if (logoClicks === 4) {
                    resetLogoClicks();
                    sessionStorage.setItem('teamFromLogin', 'yes');
                    window.location.href = 'Team/';
                }
            });
        }
    </script>
</body>

</html>