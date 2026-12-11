# Лабораторная № 6 — ML-сервис в Kubernetes, вариант B

Учебная основа: [toxy-rabbit/k8s-ml-inference-lab](https://github.com/toxy-rabbit/k8s-ml-inference-lab), коммит `63d3bbeab88549ef04d230ddf50ca01da9bea6a6`. Каталог содержит версии v1.0 (псевдотекст), v2.0 (параметр `size`) и v3.0 (оценка стоимости билета «Титаника»). `k8s/` — исходная конфигурация, `k8s-ready/` добавляет пробу, `k8s-v2/` и `k8s-final/` переключают образ.

## Локальная проверка

В PowerShell из этого каталога:

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r model/requirements.txt lorem==0.1.1 httpx==0.28.1
.\.venv\Scripts\python.exe model/train.py data/titanic_train.csv
.\.venv\Scripts\python.exe tests/local.py
```

Скачайте `train.csv` из [Titanic на Kaggle](https://www.kaggle.com/competitions/titanic/data) и сохраните как `data/titanic_train.csv` (создайте каталог `data/`). В общем проекте можно вместо этого указать путь к набору первой лабораторной, `../titanic_train.csv`. Нужны колонки `Pclass,Sex,Age,SibSp,Parch,Fare`. Исходный CSV не входит в репозиторий. `model.pkl` создаётся локально и включается в образ при сборке; не загружайте сторонние pickle-файлы.

## Прогон в Kubernetes

В Docker Desktop включите Kubernetes, для одного узла выберите Kubeadm. Дождитесь, пока следующая команда покажет узел `Ready`:

```powershell
kubectl --context docker-desktop get nodes
pwsh -NoProfile -File ./run-kubernetes.ps1 -Student 01
```

Замените `01` своим номером по списку. Скрипт выполняется в отдельном **новом** namespace: он не перезаписывает ранее созданный namespace и не изменяет текущий глобальный контекст. Доступ к API идёт через локальный `kubectl port-forward` на `127.0.0.1:18086`; если порт занят, передайте `-LocalPort`. Kubernetes должен видеть локально собранные образы. Для minikube можно передать `-Context minikube`: скрипт передаст образы через `minikube image load`.

Сценарий намеренно дважды пересобирает локальный тег `v1.0`, чтобы показать различие между ошибкой `/infer` и провалом `/health`. Финальный рабочий образ — `v3.0`. Применить только финальные манифесты для namespace из примера можно командой `kubectl --context docker-desktop apply -k k8s-final` после сборки `docker build -t inference-api:v3.0 model`.

## Что снять для сдачи

См. [отчёт и чек-лист](REPORT.md). Сценарий сохраняет исходные выводы команд. Скриншоты можно снять при просмотре соответствующих логов из `evidence/k8s-*/`, даже после перехода к следующей версии, или получить снимки открытых в Chromium фрагментов этих же логов:

```powershell
python tests/capture_logs.py evidence/k8s-YYYYMMDD-HHMMSS-mmm
```

Подставьте путь конкретного завершённого прогона. Снимки сохранятся в его папку `screenshots/`.
